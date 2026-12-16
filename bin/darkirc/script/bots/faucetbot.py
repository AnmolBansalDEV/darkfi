#!/usr/bin/env python3
import asyncio
import json
import logging
import os
import re
import sys
import time

HOST = "127.0.0.1"
PORT = 6667
CHANNEL = "#dev"
NICK = "faucetbot"
DRK = ["drk"]
AMOUNT = "0.1"
TOKEN = "DRK"
COOLDOWN = 24 * 3600
DAILY_CAP = 100
STATE = "faucetbot.json"
CMD_TIMEOUT = 300
BLOCK_WAIT = 120
RETRIES = 5
LOCK_WINDOW = 1800
QUEUE_MAX = 20
SPLIT_COINS = 20
SPLIT_MIN = 10**8

ADDR_RE = re.compile(r"^[1-9A-HJ-NP-Za-km-z]{40,64}$")
TXID_RE = re.compile(r"Transaction ID: ([0-9a-f]{64})")
NO_FUNDS = ("Did not find any unspent coins", "Not enough balance", "Not enough native tokens")


class DrkTimeout(RuntimeError):
    pass


class Faucet:
    def __init__(self):
        self.queue = asyncio.Queue(QUEUE_MAX)
        self.last_broadcast = 0
        self.wallet = asyncio.Lock()
        self.writer = None
        self.pending = set()
        self.tasks = set()
        self.busy = False
        try:
            with open(STATE) as f:
                self.state = json.load(f)
        except FileNotFoundError:
            self.state = {"addrs": {}, "paid": []}

    def save(self):
        tmp = STATE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(self.state, f)
        os.replace(tmp, STATE)

    async def say(self, msg):
        if self.writer is None:
            logging.warning("Not connected, dropping reply: %s", msg)
            return
        self.writer.write(f"PRIVMSG {CHANNEL} :{msg}\r\n".encode())
        await self.writer.drain()

    async def drk(self, *args, stdin=None):
        for _ in range(30):
            try:
                return await self.drk_once(*args, stdin=stdin)
            except DrkTimeout:
                raise
            except RuntimeError as e:
                if "Locked" not in str(e):
                    raise
                logging.info("Wallet locked by another drk, retrying")
                await asyncio.sleep(1)
        raise RuntimeError(f"drk {args[0]}: wallet stayed locked")

    async def drk_once(self, *args, stdin=None):
        proc = await asyncio.create_subprocess_exec(
            *DRK, *args,
            stdin=asyncio.subprocess.PIPE,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE)
        try:
            out, err = await asyncio.wait_for(proc.communicate(stdin), CMD_TIMEOUT)
        except asyncio.TimeoutError:
            proc.kill()
            await proc.wait()
            raise DrkTimeout(f"drk {args[0]} timed out")
        if proc.returncode != 0:
            raise RuntimeError(f"drk {args[0]}: {err.decode(errors='replace').strip()}")
        return out

    def limited(self, addr):
        now = time.time()
        day = [t for t in self.state["paid"] if now - t < 86400]
        self.state["paid"] = day
        if len(day) >= DAILY_CAP:
            return "daily limit reached, try tomorrow"
        last = self.state["addrs"].get(addr, 0)
        if now - last < COOLDOWN:
            return f"try again in {int((COOLDOWN - (now - last)) / 3600) + 1}h"
        return None

    async def request(self, nick, addr):
        if not ADDR_RE.match(addr):
            await self.say(f"{nick}: invalid address")
            return
        if addr in self.pending:
            await self.say(f"{nick}: already queued")
            return
        reason = self.limited(addr)
        if reason:
            await self.say(f"{nick}: {reason}")
            return
        if self.queue.full():
            await self.say(f"{nick}: busy, try again later")
            return
        self.pending.add(addr)
        await self.queue.put((nick, addr))
        ahead = self.queue.qsize() - 1 + self.busy
        logging.info("Queued %s for %s (%d ahead)", addr, nick, ahead)
        if ahead:
            await self.say(f"{nick}: queued, {ahead} ahead of you")

    async def transfer(self, addr):
        for attempt in range(RETRIES):
            try:
                async with self.wallet:
                    await self.drk("scan")
                    return await self.drk("transfer", AMOUNT, TOKEN, addr)
            except RuntimeError as e:
                if not any(m in str(e) for m in NO_FUNDS) or not self.locked() or attempt == RETRIES - 1:
                    raise
                logging.info("No spendable coins, waiting for the next block")
                await asyncio.sleep(BLOCK_WAIT)

    async def pay(self, nick, addr):
        try:
            tx = await self.transfer(addr)
        except RuntimeError as e:
            logging.error("Payout to %s for %s failed: %s", addr, nick, e)
            if any(m in str(e) for m in NO_FUNDS) and self.locked():
                await self.say(f"{nick}: the faucet's coins are waiting for the next block, try again in a few minutes")
            elif any(m in str(e) for m in NO_FUNDS):
                await self.say(f"{nick}: faucet is empty, !donate to refill it")
            elif "prefix mismatch" in str(e):
                await self.say(f"{nick}: that address is for another network, use a testnet address")
            elif "Invalid recipient" in str(e):
                await self.say(f"{nick}: invalid address")
            else:
                await self.say(f"{nick}: payout failed, try again later")
            return
        try:
            async with self.wallet:
                out = (await self.drk("broadcast", stdin=tx)).decode(errors="replace")
        except DrkTimeout:
            self.record(addr)
            logging.error("Broadcast to %s for %s timed out", addr, nick)
            await self.say(f"{nick}: broadcast timed out, the payment may still arrive")
            return
        except RuntimeError as e:
            logging.error("Broadcast to %s for %s failed: %s", addr, nick, e)
            await self.say(f"{nick}: payout failed, try again later")
            return
        self.record(addr)
        txid = TXID_RE.search(out)
        txid = txid.group(1) if txid else "unknown"
        logging.info("Paid %s %s to %s for %s, tx %s", AMOUNT, TOKEN, addr, nick, txid)
        await self.say(f"{nick}: sent {AMOUNT} {TOKEN}, tx {txid}")

    def locked(self):
        return time.time() - self.last_broadcast < LOCK_WINDOW

    async def balance(self):
        async with self.wallet:
            await self.drk("scan")
            out = (await self.drk("wallet", "balance")).decode(errors="replace")
        for line in out.splitlines():
            cols = [c.strip() for c in line.split("|")]
            if len(cols) == 3 and TOKEN in re.split(r"[ ,]+", cols[1]):
                return cols[2]
        return "0"

    def record(self, addr):
        now = time.time()
        self.last_broadcast = now
        self.state["addrs"][addr] = now
        self.state["paid"].append(now)
        self.save()

    async def coins(self):
        async with self.wallet:
            await self.drk("scan")
            out = (await self.drk("wallet", "coins")).decode(errors="replace")
        coins = []
        for line in out.splitlines():
            cols = [c.strip() for c in line.split("|")]
            if len(cols) > 7 and TOKEN in re.split(r"[ ,]+", cols[2]) and cols[7] == "false":
                coins.append(int(cols[3].split()[0]))
        return coins

    async def split(self):
        coins = await self.coins()
        count = len(coins)
        for value in coins:
            if count >= SPLIT_COINS or value < SPLIT_MIN or not self.queue.empty():
                break
            half = value // 2
            amount = f"{half // 10**8}.{half % 10**8:08d}"
            async with self.wallet:
                tx = await self.drk("transfer", amount, TOKEN, self.address, "--half-split")
                await self.drk("broadcast", stdin=tx)
            self.last_broadcast = time.time()
            count += 2
            logging.info("Split a %s coin, %d coins once confirmed", value, count)

    async def worker(self):
        while True:
            try:
                nick, addr = await asyncio.wait_for(self.queue.get(), BLOCK_WAIT)
            except asyncio.TimeoutError:
                try:
                    await self.split()
                except RuntimeError as e:
                    logging.info("Split skipped: %s", e)
                except Exception:
                    logging.exception("Split failed")
                continue
            self.busy = True
            try:
                reason = self.limited(addr)
                if reason:
                    await self.say(f"{nick}: {reason}")
                else:
                    await self.pay(nick, addr)
            except Exception:
                logging.exception("Payout crashed")
            finally:
                self.busy = False
                self.pending.discard(addr)

    async def handle(self, line):
        parts = line.split(" ", 3)
        if len(parts) < 4 or parts[1] != "PRIVMSG" or parts[2] != CHANNEL:
            return
        nick = parts[0][1:].split("!", 1)[0].lower()
        words = parts[3][1:].split()
        if not words or nick == NICK.lower():
            return
        if words[0] == "!drip":
            if len(words) != 2:
                await self.say(f"{nick}: usage: !drip <testnet address>")
                return
            await self.request(nick, words[1])
        elif words[0] == "!donate":
            await self.say(f"{nick}: send testnet {TOKEN} to {self.address}")
        elif words[0] == "!balance":
            try:
                await self.say(f"{nick}: faucet has {await self.balance()} {TOKEN}")
            except RuntimeError as e:
                logging.error("Balance check failed: %s", e)
                await self.say(f"{nick}: balance check failed, try again later")
        elif words[0] == "!faucet":
            await self.say(f"{nick}: !drip <testnet address> sends {AMOUNT} {TOKEN}, "
                           f"!donate shows where to send {TOKEN}, !balance shows what is left")

    async def session(self):
        logging.info("Connecting to %s:%d", HOST, PORT)
        reader, self.writer = await asyncio.open_connection(HOST, PORT)
        for cmd in ["CAP LS 302", "CAP REQ :no-history", "CAP REQ :no-autojoin",
                    f"NICK {NICK}", f"USER {NICK} 0 * :{NICK}", "CAP END", f"JOIN {CHANNEL}"]:
            self.writer.write(f"{cmd}\r\n".encode())
        await self.writer.drain()
        logging.info("Joined %s as %s", CHANNEL, NICK)
        waiting_pong = False
        while True:
            try:
                raw = await asyncio.wait_for(reader.readline(), 120)
            except asyncio.TimeoutError:
                if waiting_pong:
                    raise ConnectionError("no PONG from darkirc")
                self.writer.write(f"PING {NICK}\r\n".encode())
                await self.writer.drain()
                waiting_pong = True
                continue
            if not raw:
                raise ConnectionError("darkirc closed the connection")
            waiting_pong = False
            line = raw.decode(errors="replace").rstrip("\r\n")
            logging.debug("<-- %s", line)
            task = asyncio.create_task(self.dispatch(line))
            self.tasks.add(task)
            task.add_done_callback(self.tasks.discard)

    async def dispatch(self, line):
        try:
            await self.handle(line)
        except Exception:
            logging.exception("Failed to handle: %s", line)

    async def run(self):
        while True:
            try:
                self.address = (await self.drk("wallet", "address")).decode().strip()
                break
            except RuntimeError as e:
                logging.error("Cannot read the faucet address, retrying in 30s: %s", e)
                await asyncio.sleep(30)
        logging.info("Faucet address %s", self.address)
        self.worker_task = asyncio.create_task(self.worker())
        delay = 5
        while True:
            start = time.time()
            try:
                await self.session()
            except (OSError, ConnectionError) as e:
                logging.error("Disconnected: %s", e)
            finally:
                if self.writer is not None:
                    self.writer.close()
                    self.writer = None
            delay = 5 if time.time() - start > 300 else min(delay * 2, 300)
            logging.info("Reconnecting in %ds", delay)
            await asyncio.sleep(delay)


if __name__ == "__main__":
    logging.basicConfig(format="%(asctime)s [%(levelname)s] %(message)s",
                        level=logging.DEBUG if "-v" in sys.argv else logging.INFO,
                        datefmt="%Y-%m-%d %H:%M:%S")
    asyncio.run(Faucet().run())
