#!/usr/bin/env python3
"""MapPlus trips log (MapPlusDB.trips in SavedVariables) -> Tools/trips.md. Usage: python3 Tools/trips.py"""
import datetime
import glob
import os
import re


class LuaReader:
    def __init__(self, text):
        self.s, self.i = text, 0

    def ws(self):
        s = self.s
        while self.i < len(s):
            if s[self.i] in " \t\r\n,;":
                self.i += 1
            elif s.startswith("--", self.i):
                j = s.find("\n", self.i)
                self.i = len(s) if j < 0 else j
            else:
                break

    def value(self):
        self.ws()
        s, c = self.s, self.s[self.i]
        if c == "{":
            return self.table()
        if c == '"':
            return self.string()
        for word, v in (("true", True), ("false", False), ("nil", None)):
            if s.startswith(word, self.i):
                self.i += len(word)
                return v
        m = re.compile(r"-?[0-9.eE+-]+").match(s, self.i)
        self.i = m.end()
        t = m.group(0)
        return float(t) if any(ch in t for ch in ".eE") else int(t)

    def string(self):
        s, i, out = self.s, self.i + 1, []
        while s[i] != '"':
            if s[i] == "\\":
                n = s[i + 1]
                if n.isdigit():
                    m = re.compile(r"\d{1,3}").match(s, i + 1)
                    out.append(chr(int(m.group(0))))
                    i = m.end()
                    continue
                out.append({"n": "\n", "t": "\t"}.get(n, n))
                i += 2
            else:
                out.append(s[i])
                i += 1
        self.i = i + 1
        raw = "".join(out)
        try:
            return raw.encode("latin-1").decode("utf-8")
        except (UnicodeEncodeError, UnicodeDecodeError):
            return raw

    def table(self):
        self.i += 1
        t, n = {}, 1
        while True:
            self.ws()
            if self.s[self.i] == "}":
                self.i += 1
                return t
            if self.s[self.i] == "[":
                self.i += 1
                k = self.value()
                self.ws()
                self.i += 1  # ]
                self.ws()
                self.i += 1  # =
                t[k] = self.value()
            else:
                v = self.value()
                if v is not None:  # the game writes { nil, x, ... } for tables starting at [2]
                    t[n] = v
                n += 1

    def globals(self):
        out = {}
        while True:
            self.ws()
            m = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)\s*=").match(self.s, self.i)
            if not m:
                return out
            self.i = m.end()
            out[m.group(1)] = self.value()


HERE = os.path.dirname(os.path.abspath(__file__))
WTF = os.path.join(HERE, "..", "..", "..", "..", "WTF", "Account")
OUT = os.path.join(HERE, "trips.md")


def hms(sec):
    sec = int(sec)
    return "%d:%02d:%02d" % (sec // 3600, sec // 60 % 60, sec % 60)


def when(t):
    return datetime.datetime.fromtimestamp(int(t)).strftime("%Y-%m-%d %H:%M")


# выручка по текущим ценам Auctionator (рыночная m): саронит - слитками (2 руды = слиток),
# кристаллизованное - извечным (10 = 1), остальное как есть; без цены - не считается
ITEMS = {"Саронитовая руда": (36913, .5), "Титановая руда": (36910, 1),
         "Кристаллизованный воздух": (35623, .1), "Кристаллизованная земля": (35624, .1),
         "Кристаллизованный огонь": (36860, .1), "Кристаллизованная тьма": (35627, .1),
         "Кристаллизованная жизнь": (35625, .1), "Кристаллизованная вода": (35622, .1),
         "Кровавый камень": (36917, 1), "Алый рубин": (36918, 1), "Солнечный хрусталь": (36920, 1),
         "Сияние осени": (36921, 1), "Кальцедоний": (36923, 1), "Небесный сапфир": (36924, 1),
         "Сумрачный кристалл": (36926, 1), "Сумеречный опал": (36927, 1), "Огромный цитрин": (36929, 1),
         "Императорский топаз": (36930, 1), "Темный нефрит": (36932, 1), "Лесной изумруд": (36933, 1)}
PRICES = {}


def load_prices(account_dir):
    f = os.path.join(account_dir, "SavedVariables", "Auctionator.lua")
    if not os.path.exists(f):
        return
    db = LuaReader(open(f, encoding="utf-8", errors="replace").read()).globals().get("AUCTIONATOR_PRICE_DATABASE") or {}
    for realm, items in db.items():
        if isinstance(items, dict) and "Neverest" in str(realm):
            for k, e in items.items():
                if isinstance(e, dict) and e.get("m") and str(k).isdigit():
                    PRICES[int(k)] = e["m"]


def value(items):
    total, any_ = 0, False
    for name, n in (items or {}).items():
        iid, k = ITEMS.get(name, (None, 0))
        if iid in PRICES:
            total, any_ = total + n * k * PRICES[iid], True
    return total if any_ else None


def gold(copper):
    return "%dз" % int(copper / 10000 + 0.5)


def rates(o):  # жил и руды в час по времени в движении; меньше минуты - нет
    mv = o.get("moving", 0)
    if mv < 60:
        return ""
    s = ", в час: жил %d, руды %d" % (o.get("veins", 0) * 3600 / mv, o.get("ore", 0) * 3600 / mv)
    if o.get("value"):
        s += ", выручка %s" % gold(o["value"] * 3600 / mv)
    return s


def trip_lines(t, head):
    mv = t.get("moving", 0)
    out = [head % ("%s - %s, %s%s" % (when(t["start"]), datetime.datetime.fromtimestamp(int(t["finish"])).strftime("%H:%M"),
                                       t.get("zone", "?"), (": " + t["route"]) if t.get("route") else "")), ""]
    out.append("Всего %s, в движении %s. Жил %d, руды %d%s%s." % (
        hms(t["finish"] - t["start"]), hms(mv), t.get("veins", 0), t.get("ore", 0),
        (", выручка " + gold(t["value"])) if t.get("value") else "", rates(t)))
    if t.get("pts"):
        ps = t.get("passed", 0)
        pr = t.get("prog", ps)
        out += ["", "Точек пройдено %d из %d (%d%%), жила на месте %d из %d долетевших (%d%%)." % (
            pr, t["pts"], pr * 100 // t["pts"], t.get("found", 0), ps, t.get("found", 0) * 100 // ps if ps else 0)]
    out.append("")
    items = t.get("items") or {}
    if items:
        out += ["| Предмет | Сколько |", "|---|---|"]
        for name, n in sorted(items.items(), key=lambda kv: -kv[1]):
            out.append("| %s | %d |" % (name, n))
        out.append("")
    return out


def main():
    files = glob.glob(os.path.join(WTF, "*", "SavedVariables", "MapPlus.lua"))
    trips, sessions = [], {}
    for f in files:
        load_prices(os.path.dirname(os.path.dirname(f)))
        db = LuaReader(open(f, encoding="utf-8", errors="replace").read()).globals().get("MapPlusDB") or {}
        t = db.get("trips") or {}
        trips += [t[k] for k in sorted(t)]
        ss = db.get("sessions") or {}
        for k in ss:
            sessions[ss[k]["start"]] = ss[k]
        if db.get("session"):
            cur = dict(db["session"])
            cur["open"] = True
            sessions[cur["start"]] = cur
    # круги одной сессии - вместе, под её заголовком; остальные поездки - сами по себе; новые сверху
    for t in trips:  # все круги - по одним, текущим ценам
        t["value"] = value(t.get("items"))
    # круги до появления сессий: подряд по одному маршруту с перерывом до GAP - тоже одна сессия
    GAP = 5 * 60
    groups, prev = {}, None
    for t in sorted(trips, key=lambda t: t["start"]):
        key = t.get("session")
        if not key:
            if t.get("route") and prev and not prev.get("session") and prev.get("route") == t["route"] \
                    and prev.get("zone") == t.get("zone") and t["start"] - prev["finish"] <= GAP:
                key = prev["_key"]
            else:
                key = ("trip", t["start"]) if not t.get("route") else t["start"]
        t["_key"] = key
        groups.setdefault(key, []).append(t)
        if t.get("route"):  # поездка без маршрута между кругами цепочку не рвёт
            prev = t
    for key in [k for k, v in groups.items() if not isinstance(k, tuple) and len(v) == 1 and k not in sessions
                and not v[0].get("session")]:
        groups[("trip", key)] = groups.pop(key)  # одиночный круг без сессии - просто поездка
    entries = sorted(groups.items(), key=lambda kv: min(t["start"] for t in kv[1]), reverse=True)
    out = ["# Поездки за рудой (MapPlus)", "",
           "По дате, новые сверху; круги одной сессии - под её заголовком. Время в движении - только в полёте; в час - по нему. Выручка - по текущим ценам Auctionator: саронит слитками, кристаллизованное извечным.", ""]
    nses = 0
    for key, laps in entries:
        laps.sort(key=lambda t: t["start"])
        if isinstance(key, tuple):
            out += trip_lines(laps[0], "## %s")
            continue
        nses += 1
        ss = dict(sessions[key]) if key in sessions else None
        if ss is not None:
            ss["value"] = sum(t["value"] or 0 for t in laps) or None
        if ss is None:  # сессия не закрыта или пустая - итог по кругам журнала
            ss = {"start": key, "finish": max(t["finish"] for t in laps), "laps": len(laps),
                  "zone": laps[0].get("zone"), "route": laps[0].get("route"),
                  "veins": sum(t.get("veins", 0) for t in laps), "ore": sum(t.get("ore", 0) for t in laps),
                  "moving": sum(t.get("moving", 0) for t in laps)}
            ss["value"] = sum(t["value"] or 0 for t in laps) or None
        out += ["## Сессия %s - %s, %s%s%s" % (when(ss["start"]), datetime.datetime.fromtimestamp(int(ss["finish"])).strftime("%H:%M"),
                                              ss.get("zone") or "?", (": " + ss["route"]) if ss.get("route") else "",
                                              " (не закончена)" if ss.get("open") else ""), ""]
        out += ["Кругов %d, всего %s, в движении %s. Жил %d, руды %d%s%s." % (
            len(laps), hms(ss["finish"] - ss["start"]), hms(ss.get("moving", 0)), ss.get("veins", 0),
            ss.get("ore", 0), (", выручка " + gold(ss["value"])) if ss.get("value") else "", rates(ss)), ""]
        for n, t in enumerate(laps, 1):
            out += trip_lines(t, "### Круг %d: %%s" % n)
    open(OUT, "w", encoding="utf-8").write("\n".join(out) + "\n")
    print("%s: поездок %d, сессий %d" % (OUT, len(trips), nses))


if __name__ == "__main__":
    main()
