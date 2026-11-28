#!/usr/bin/env python3.11
"""Extract per-bit TB IO delays from PT TT SDF.

For each DUT input bit, walk INTERCONNECT + combo IOPATH to the first
capturing FF D pin (min delay). Also take max clock arrival at that FF CP
and the FF HOLD check. SDF already annotates those internal arcs, so the
TB delay cell is the *external* residue that makes VIP edge-change miss
hold, plus 1 timescale precision (1 ps):

    T_tb = max(0, T_clk_max + T_hold - T_data_min) + 0.001

Outputs:
  common/llc_io_bit_delay.svh
  common/llc_io_bit_delay.json
"""
from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys
from collections import defaultdict
from heapq import heappop, heappush

PREC_NS = 0.001  # timescale 1ns/1ps
INF = 1e9

RE_CELLTYPE = re.compile(r"\(CELLTYPE\s+\"([^\"]+)\"\)")
RE_INSTANCE = re.compile(r"\(INSTANCE\s+([^)]*)\)")
RE_INTER = re.compile(
    r"\(INTERCONNECT\s+(\S+)\s+(\S+)\s+(\([^)]+\))(?:\s+(\([^)]+\)))?"
)
RE_IOPATH = re.compile(
    r"\(IOPATH\s+(\([^)]+\)|\S+)\s+(\S+)\s+(\([^)]+\))(?:\s+(\([^)]+\)))?"
)
RE_HOLD = re.compile(
    r"\(HOLD\s+\((?:posedge|negedge)\s+(\S+)\)\s+.*?\((?:posedge|negedge)\s+(\S+)\)\s+(\([^)]+\))"
)
RE_SETUP = re.compile(
    r"\(SETUP\s+\((?:posedge|negedge)\s+(\S+)\)\s+.*?\((?:posedge|negedge)\s+(\S+)\)\s+(\([^)]+\))"
)
RE_DELAY_PAIR = re.compile(r"[-+0-9.eE]+")
RE_PORT_DECL = re.compile(r"^(input|output|inout)\s+(?:\[(\d+)\s*:\s*(\d+)\]\s+)?(\w+)")


def parse_delay_group(s: str | None) -> tuple[float, float]:
    if not s:
        return 0.0, 0.0
    nums = [float(x) for x in RE_DELAY_PAIR.findall(s)]
    if not nums:
        return 0.0, 0.0
    return min(nums), max(nums)


def iopath_pin(tok: str) -> str:
    tok = tok.strip()
    if tok.startswith("("):
        m = re.search(r"\b(CP|CK|CLK|E|TE|D|CDN|SDN|I)\b", tok)
        return m.group(1) if m else tok.strip("()")
    return tok


def split_inst_pin(name: str) -> tuple[str | None, str]:
    if "/" not in name:
        return None, name
    inst, pin = name.rsplit("/", 1)
    return inst, pin


def quantize_up(ns: float, step: float = PREC_NS) -> float:
    if ns <= 0:
        return step
    return math.ceil(ns / step - 1e-12) * step


def parse_llc_top_ports(netlist: str) -> dict[str, dict]:
    ports: dict[str, dict] = {}
    in_top = False
    with open(netlist, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("module llc_top "):
                in_top = True
                continue
            if in_top and line.startswith("module "):
                break
            if not in_top:
                continue
            m = RE_PORT_DECL.match(line.strip())
            if not m:
                if line.strip() == ");" and ports:
                    break
                continue
            direc, hi, lo, name = m.group(1), m.group(2), m.group(3), m.group(4)
            width = 1
            if hi is not None:
                width = abs(int(hi) - int(lo)) + 1
            bits = [name] if width == 1 else [f"{name}[{i}]" for i in range(width)]
            ports[name] = {"dir": direc, "width": width, "bits": bits}
    if "clk" not in ports:
        raise SystemExit(f"failed to parse llc_top ports from {netlist}")
    return ports


def parse_sdf(path: str):
    """Stream-parse SDF. Returns interconnect, iopath, seq info."""
    ic_fwd = defaultdict(list)  # src -> [(dst, dmin, dmax)]
    iopath = defaultdict(list)  # inst -> [(inpin, outpin, dmin, dmax)]
    seq_d_pins: dict[str, set[str]] = {}
    seq_clk: dict[str, str] = {}
    hold_max: dict[str, float] = {}
    celltype: dict[str, str] = {}

    ctype = ""
    inst = ""
    in_timingcheck = False

    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if "(CELLTYPE" in line:
                m = RE_CELLTYPE.search(line)
                ctype = m.group(1) if m else ctype
                inst = ""
                in_timingcheck = False
                continue
            if "(INSTANCE" in line:
                m = RE_INSTANCE.search(line)
                inst = (m.group(1).strip() if m else "") or ""
                if inst:
                    celltype[inst] = ctype
                continue
            if "(TIMINGCHECK" in line:
                in_timingcheck = True
                continue
            if "(INTERCONNECT" in line:
                m = RE_INTER.search(line)
                if not m:
                    continue
                src, dst, g1, g2 = m.group(1), m.group(2), m.group(3), m.group(4)
                rmin, rmax = parse_delay_group(g1)
                fmin, fmax = parse_delay_group(g2) if g2 else (rmin, rmax)
                ic_fwd[src].append((dst, min(rmin, fmin), max(rmax, fmax)))
                continue
            if "(IOPATH" in line:
                m = RE_IOPATH.search(line)
                if not m or not inst:
                    continue
                ipin = iopath_pin(m.group(1))
                opin = iopath_pin(m.group(2))
                rmin, rmax = parse_delay_group(m.group(3))
                fmin, fmax = parse_delay_group(m.group(4)) if m.group(4) else (rmin, rmax)
                iopath[inst].append((ipin, opin, min(rmin, fmin), max(rmax, fmax)))
                continue
            if in_timingcheck and inst:
                if "(HOLD" in line:
                    m = RE_HOLD.search(line)
                    if m:
                        dpin, cpin, g = m.group(1), m.group(2), m.group(3)
                        seq_d_pins.setdefault(inst, set()).add(dpin)
                        seq_clk[inst] = cpin
                        _, hmax = parse_delay_group(g)
                        hold_max[inst] = max(hold_max.get(inst, 0.0), hmax)
                elif "(SETUP" in line:
                    m = RE_SETUP.search(line)
                    if m:
                        dpin, cpin = m.group(1), m.group(2)
                        seq_d_pins.setdefault(inst, set()).add(dpin)
                        seq_clk.setdefault(inst, cpin)

    # collapse duplicate iopath (COND) to min/max per (in,out)
    iopath_mm: dict[str, dict[tuple[str, str], tuple[float, float]]] = {}
    for inst, arcs in iopath.items():
        mm = iopath_mm.setdefault(inst, {})
        for ipin, opin, dmin, dmax in arcs:
            key = (ipin, opin)
            if key in mm:
                a, b = mm[key]
                mm[key] = (min(a, dmin), max(b, dmax))
            else:
                mm[key] = (dmin, dmax)
    return ic_fwd, iopath_mm, seq_d_pins, seq_clk, hold_max, celltype


def is_dff_data(inst: str | None, pin: str, seq_d_pins: dict) -> bool:
    if inst is None:
        return False
    pins = seq_d_pins.get(inst)
    return bool(pins) and pin in pins and pin not in ("CDN", "SDN", "CP", "CK")


def reconstruct(prev: dict, node: str) -> list[dict]:
    steps = []
    cur = node
    seen = set()
    while cur in prev and cur not in seen:
        seen.add(cur)
        kind, pred, extra = prev[cur]
        steps.append({"to": cur, "from": pred, "kind": kind, **extra})
        cur = pred
    steps.reverse()
    return steps


def min_path_to_d(
    start: str,
    ic_fwd,
    iopath_mm,
    seq_d_pins,
    max_nodes: int = 400000,
):
    """Dijkstra min delay from port to first FF D. Returns (delay, end, prev)."""
    dist = {start: 0.0}
    prev: dict = {}
    pq = [(0.0, start)]
    visited = 0
    best = None
    while pq:
        d, node = heappop(pq)
        if d != dist.get(node):
            continue
        visited += 1
        if visited > max_nodes:
            break
        inst, pin = split_inst_pin(node)
        if is_dff_data(inst, pin, seq_d_pins):
            best = (d, node, prev)
            break
        for dst, dmin, _dmax in ic_fwd.get(node, ()):
            nd = d + dmin
            if nd < dist.get(dst, INF):
                dist[dst] = nd
                prev[dst] = ("interconnect", node, {"ic_min": dmin})
                heappush(pq, (nd, dst))
        if inst and inst in iopath_mm and inst not in seq_d_pins:
            for (ipin, opin), (imin, _imax) in iopath_mm[inst].items():
                if ipin != pin:
                    continue
                onode = f"{inst}/{opin}"
                nd = d + imin
                if nd < dist.get(onode, INF):
                    dist[onode] = nd
                    prev[onode] = ("iopath", node, {"cell": inst, "in": ipin, "out": opin, "iopath_min": imin})
                    heappush(pq, (nd, onode))
    return best


def max_clk_to_cps(clk: str, ic_fwd, iopath_mm, seq_d_pins, seq_clk, celltype, need_insts=None):
    """Forward walk *clock tree only* (CK*/ZCTS*), record max arrival at FF CP."""

    def is_clk_buf(inst: str) -> bool:
        ct = (celltype.get(inst) or "").upper()
        n = inst.upper()
        if ct.startswith("CK") or "CTS" in ct:
            return True
        if "ZCTS" in n or "CTSBUF" in n or "CTSINV" in n:
            return True
        return False

    dist = {clk: 0.0}
    dq = [clk]
    seen_relax = 0
    while dq:
        node = dq.pop()
        d = dist[node]
        seen_relax += 1
        if seen_relax > 2_000_000:
            break
        inst, pin = split_inst_pin(node)
        if inst in seq_d_pins and seq_clk.get(inst) == pin:
            continue
        for dst, _dmin, dmax in ic_fwd.get(node, ()):
            dinst, dpin = split_inst_pin(dst)
            clk_dest = (
                (dinst in seq_d_pins and seq_clk.get(dinst) == dpin)
                or (dinst and is_clk_buf(dinst))
            )
            if not clk_dest:
                continue
            nd = d + dmax
            if nd > dist.get(dst, -1.0) + 1e-15:
                dist[dst] = nd
                dq.append(dst)
        if inst and is_clk_buf(inst) and inst in iopath_mm:
            for (ipin, opin), (_imin, imax) in iopath_mm[inst].items():
                if ipin != pin:
                    continue
                onode = f"{inst}/{opin}"
                nd = d + imax
                if nd > dist.get(onode, -1.0) + 1e-15:
                    dist[onode] = nd
                    dq.append(onode)

    clk_at = {}
    insts = need_insts if need_insts is not None else seq_clk.keys()
    for inst in insts:
        cpin = seq_clk.get(inst)
        if not cpin:
            continue
        node = f"{inst}/{cpin}"
        if node in dist:
            clk_at[inst] = dist[node]
    return clk_at


def min_path_from_q(start_port: str, ic_fwd, iopath_mm, seq_d_pins, max_nodes=400000):
    """Backward min delay from output port to a launching FF Q."""
    rev = defaultdict(list)
    for src, edges in ic_fwd.items():
        for dst, dmin, dmax in edges:
            rev[dst].append((src, dmin, dmax))
    dist = {start_port: 0.0}
    prev: dict = {}
    pq = [(0.0, start_port)]
    visited = 0
    while pq:
        d, node = heappop(pq)
        if d != dist.get(node):
            continue
        visited += 1
        if visited > max_nodes:
            break
        inst, pin = split_inst_pin(node)
        if inst in seq_d_pins and pin in ("Q", "QN", "QZ"):
            return d, node, prev
        for src, dmin, _dmax in rev.get(node, ()):
            nd = d + dmin
            if nd < dist.get(src, INF):
                dist[src] = nd
                prev[src] = ("interconnect", node, {"ic_min": dmin})
                heappush(pq, (nd, src))
        if inst and inst in iopath_mm and inst not in seq_d_pins:
            for (ipin, opin), (imin, _imax) in iopath_mm[inst].items():
                if opin != pin:
                    continue
                inode = f"{inst}/{ipin}"
                nd = d + imin
                if nd < dist.get(inode, INF):
                    dist[inode] = nd
                    prev[inode] = ("iopath", node, {"cell": inst, "in": ipin, "out": opin, "iopath_min": imin})
                    heappush(pq, (nd, inode))
    return None


def fmt_ns(x: float) -> str:
    return f"{x:.6f}"


def write_svh(path: str, results: dict, ports: dict):
    lines = [
        "// Auto-generated by scripts/extract_io_sdf_delay.py — do not edit.",
        "// Per-bit TB delay (ns). T_tb = max(0, Tclk_max+Thold-Tdata_min) + 1ps.",
        "`ifndef LLC_IO_BIT_DELAY_SVH",
        "`define LLC_IO_BIT_DELAY_SVH",
        "",
    ]
    for name, info in ports.items():
        if name == "clk":
            continue
        bits = info["bits"]
        arr = []
        for b in bits:
            rec = results.get(b)
            arr.append(fmt_ns(rec["t_tb"]) if rec else fmt_ns(PREC_NS))
        if info["width"] == 1:
            lines.append(f"localparam realtime LLC_DLY_{name} [0:0] = '{{{arr[0]}}};")
        else:
            w = info["width"]
            body = ", ".join(f"{i}: {arr[i]}" for i in range(w))
            lines.append(f"localparam realtime LLC_DLY_{name} [0:{w-1}] = '{{{body}}};")
    lines += ["", "`endif", ""]
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


TRACE_BITS = [
    "s_wdata[0]", "s_wdata[1]", "s_wdata[127]", "s_wdata[255]",
    "s_wstrb[0]", "s_wstrb[31]", "s_wvalid", "s_wready",
    "s_awaddr[0]", "s_awvalid", "s_awready",
    "s_rdata[0]", "s_rdata[255]", "s_rvalid",
    "m_wdata[0]", "m_wdata[255]", "m_rdata[0]", "m_rdata[255]",
    "paddr[0]", "pwdata[0]", "prdata[0]", "psel",
]

# AXI/APB 握手必须同通道同延迟。VIP 在 delay cell 外侧采样，
# valid/ready/last 若比数据早到或 B 比 W 早到，会报 bvalid_interrupted。
CHANNEL_GROUPS = [
    ["s_awid", "s_awaddr", "s_awlen", "s_awsize", "s_awburst", "s_awqos",
     "s_awatop", "s_awuser", "s_awvalid", "s_awready"],
    ["s_wdata", "s_wstrb", "s_wlast", "s_wvalid", "s_wready"],
    ["s_bid", "s_bresp", "s_bvalid", "s_bready"],
    ["s_arid", "s_araddr", "s_arlen", "s_arsize", "s_arburst", "s_arqos",
     "s_aruser", "s_arvalid", "s_arready"],
    ["s_rid", "s_rdata", "s_rresp", "s_rlast", "s_rvalid", "s_rready"],
    ["m_awid", "m_awaddr", "m_awlen", "m_awsize", "m_awburst", "m_awqos",
     "m_awatop", "m_awvalid", "m_awready"],
    ["m_wdata", "m_wstrb", "m_wlast", "m_wvalid", "m_wready"],
    ["m_bid", "m_bresp", "m_bvalid", "m_bready"],
    ["m_arid", "m_araddr", "m_arlen", "m_arsize", "m_arburst", "m_arqos",
     "m_arvalid", "m_arready"],
    ["m_rid", "m_rdata", "m_rresp", "m_rlast", "m_rvalid", "m_rready"],
    ["psel", "penable", "pwrite", "paddr", "pwdata", "prdata", "pready", "pslverr"],
]
# 这些总线保持 per-bit（数据通道）。握手/控制抬到该通道 max。
DATA_BUSES = {
    "s_wdata", "s_wstrb", "s_awaddr", "s_awid", "s_arid", "s_araddr",
    "s_rdata", "s_rid", "m_wdata", "m_wstrb", "m_awaddr", "m_awid",
    "m_arid", "m_araddr", "m_rdata", "m_rid", "paddr", "pwdata", "prdata",
}


def equalize_handshake(results: dict, ports: dict) -> None:
    for group in CHANNEL_GROUPS:
        bits = []
        for name in group:
            info = ports.get(name)
            if not info:
                continue
            bits.extend(info["bits"])
        if not bits:
            continue
        mx = max(results[b]["t_tb"] for b in bits if b in results)
        mx = max(mx, PREC_NS)
        for name in group:
            info = ports.get(name)
            if not info:
                continue
            if name in DATA_BUSES:
                continue
            for b in info["bits"]:
                rec = results.get(b)
                if not rec:
                    continue
                if rec["t_tb"] < mx:
                    rec["t_tb"] = mx
                    rec["note"] = (rec.get("note") or "") + f"; handshake align to {mx:.6f} ns"
        # 写通道与响应通道：B 相对 W、R 相对 AR 不能更早出现在 VIP 侧
    # W 与 B、AR 与 R 再对齐一次（取两边 max）
    paired = [
        (["s_wdata", "s_wstrb", "s_wlast", "s_wvalid", "s_wready"],
         ["s_bid", "s_bresp", "s_bvalid", "s_bready"]),
        (["s_arid", "s_araddr", "s_arlen", "s_arsize", "s_arburst", "s_arqos",
          "s_aruser", "s_arvalid", "s_arready"],
         ["s_rid", "s_rdata", "s_rresp", "s_rlast", "s_rvalid", "s_rready"]),
        (["m_wdata", "m_wstrb", "m_wlast", "m_wvalid", "m_wready"],
         ["m_bid", "m_bresp", "m_bvalid", "m_bready"]),
        (["m_arid", "m_araddr", "m_arlen", "m_arsize", "m_arburst", "m_arqos",
          "m_arvalid", "m_arready"],
         ["m_rid", "m_rdata", "m_rresp", "m_rlast", "m_rvalid", "m_rready"]),
    ]
    for a_names, b_names in paired:
        bits = []
        for name in a_names + b_names:
            info = ports.get(name)
            if info:
                bits.extend(info["bits"])
        if not bits:
            continue
        mx = max(results[b]["t_tb"] for b in bits if b in results)
        for name in a_names + b_names:
            if name in DATA_BUSES:
                continue
            info = ports.get(name)
            if not info:
                continue
            for b in info["bits"]:
                rec = results.get(b)
                if rec and rec["t_tb"] < mx:
                    rec["t_tb"] = mx
                    rec["note"] = (rec.get("note") or "") + f"; W/B or AR/R align {mx:.6f} ns"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sdf", required=True)
    ap.add_argument("--netlist", required=True)
    ap.add_argument("--svh", required=True)
    ap.add_argument("--json", required=True)
    args = ap.parse_args()

    sys.setrecursionlimit(10000)
    print(f"parse ports {args.netlist}", flush=True)
    ports = parse_llc_top_ports(args.netlist)
    print(f"parse sdf {args.sdf}", flush=True)
    ic_fwd, iopath_mm, seq_d_pins, seq_clk, hold_max, celltype = parse_sdf(args.sdf)
    print(
        f"  interconnect srcs={len(ic_fwd)} seq_ff={len(seq_d_pins)} combo_cells={len(iopath_mm)}",
        flush=True,
    )
    results = {}
    n_in = n_out = n_miss = 0
    input_hits = {}  # bit -> (tdata, end, prev)
    need_ff = set()
    print("min path port → first D", flush=True)
    for name, info in ports.items():
        if name == "clk" or info["dir"] != "input":
            continue
        for bit in info["bits"]:
            hit = min_path_to_d(bit, ic_fwd, iopath_mm, seq_d_pins)
            if hit:
                input_hits[bit] = hit
                einst, _ = split_inst_pin(hit[1])
                if einst:
                    need_ff.add(einst)
    print(f"  input bits with FF={len(input_hits)} unique FF={len(need_ff)}", flush=True)
    print("max clock arrival (reverse from those CP)", flush=True)
    clk_at = max_clk_to_cps(
        "clk", ic_fwd, iopath_mm, seq_d_pins, seq_clk, celltype, need_insts=need_ff
    )
    print(f"  ff with clk arrival={len(clk_at)}", flush=True)

    for name, info in ports.items():
        if name == "clk":
            continue
        direction = info["dir"]
        for bit in info["bits"]:
            rec = {
                "port": bit,
                "bus": name,
                "dir": direction,
                "t_data_min": None,
                "t_clk_max": None,
                "t_hold": None,
                "t_tb": PREC_NS,
                "endpoint": None,
                "celltype": None,
                "trace": [],
                "note": "",
            }
            if direction == "input":
                hit = input_hits.get(bit)
                if not hit:
                    rec["note"] = "no FF D reachable; TB delay = 1ps (break edge/hold)"
                    n_miss += 1
                else:
                    tdata, end, prev = hit
                    einst, _ = split_inst_pin(end)
                    tclk = clk_at.get(einst)
                    thold = hold_max.get(einst, 0.0)
                    rec["t_data_min"] = tdata
                    rec["t_hold"] = thold
                    rec["endpoint"] = end
                    rec["celltype"] = celltype.get(einst, "")
                    rec["t_pin2d_plus_1ps"] = quantize_up(tdata + PREC_NS)
                    if tclk is None:
                        # clock tree walk missed this CP: implant 寄存器前 + 1ps
                        rec["t_clk_max"] = None
                        rec["t_tb"] = quantize_up(tdata + PREC_NS)
                        rec["residue"] = None
                        rec["note"] = (
                            "no clk arrival on this FF; implant Tpin2d+1ps"
                        )
                    else:
                        residue = tclk + thold - tdata
                        rec["t_clk_max"] = tclk
                        rec["residue"] = residue
                        rec["t_tb"] = quantize_up(max(0.0, residue) + PREC_NS)
                        rec["note"] = (
                            "T_tb=max(0,Tclk_max+Thold-Tpin2d)+1ps; "
                            "pin2d already in SDF, not double-counted"
                        )
                    if bit in TRACE_BITS:
                        rec["trace"] = reconstruct(prev, end)
                    n_in += 1
            else:
                hit = min_path_from_q(bit, ic_fwd, iopath_mm, seq_d_pins)
                if not hit:
                    rec["note"] = "no launching Q found; TB delay = 1ps (break combo loop)"
                    n_miss += 1
                else:
                    tq2p, end, prev = hit
                    rec["t_data_min"] = tq2p
                    rec["t_tb"] = PREC_NS
                    rec["endpoint"] = end
                    einst, _ = split_inst_pin(end)
                    rec["celltype"] = celltype.get(einst, "")
                    rec["note"] = (
                        "output: Q→port already in SDF; implant 1ps only "
                        "(avoid 0-delay VIP loop, no double-count)"
                    )
                    if bit in TRACE_BITS:
                        rec["trace"] = reconstruct(prev, end)
                    n_out += 1
            results[bit] = rec

    equalize_handshake(results, ports)

    os.makedirs(os.path.dirname(args.svh) or ".", exist_ok=True)
    write_svh(args.svh, results, ports)
    summary = {
        "sdf": args.sdf,
        "netlist": args.netlist,
        "precision_ns": PREC_NS,
        "formula_input": "T_tb = max(0, T_clk_max + T_hold - T_data_min) + 0.001",
        "formula_output": "T_tb = 0.001 (Q-to-port already in SDF)",
        "counts": {"input_ok": n_in, "output_ok": n_out, "miss": n_miss, "bits": len(results)},
        "wdata_stats": {},
        "results": {k: results[k] for k in TRACE_BITS if k in results},
        "all": results,
    }
    wvals = [results[f"s_wdata[{i}]"]["t_tb"] for i in range(256) if f"s_wdata[{i}]" in results]
    wd = [results[f"s_wdata[{i}]"]["t_data_min"] for i in range(256)
          if results.get(f"s_wdata[{i}]", {}).get("t_data_min") is not None]
    if wvals:
        summary["wdata_stats"] = {
            "t_tb_min": min(wvals),
            "t_tb_max": max(wvals),
            "t_tb_unique": len(set(wvals)),
            "t_pin2d_min": min(wd) if wd else None,
            "t_pin2d_max": max(wd) if wd else None,
        }
    with open(args.json, "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2)
    print(f"wrote {args.svh} and {args.json}", flush=True)
    print(json.dumps(summary["counts"], indent=2), flush=True)
    print("s_wdata stats", summary["wdata_stats"], flush=True)
    for k in TRACE_BITS[:4]:
        r = results.get(k)
        if r:
            print(
                f"  {k}: pin2d={r['t_data_min']} clk={r['t_clk_max']} "
                f"hold={r['t_hold']} t_tb={r['t_tb']} end={r['endpoint']}",
                flush=True,
            )
    return 0


if __name__ == "__main__":
    sys.exit(main())
