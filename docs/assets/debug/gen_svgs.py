#!/usr/bin/env python3
"""Generate flowchart SVGs for the LLC VIP debug archive."""
from pathlib import Path

OUT = Path(__file__).parent
FONT = "Segoe UI, PingFang SC, Noto Sans SC, Microsoft YaHei, sans-serif"
MONO = "Consolas, Sarasa Mono SC, monospace"


def svg(w, h, body, title=""):
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" role="img" aria-label="{title}">
  <rect width="{w}" height="{h}" fill="#fffcf6"/>
  <style>
    .t {{ font-family: {FONT}; }}
    .m {{ font-family: {MONO}; }}
  </style>
{body}
</svg>
'''


def box(x, y, w, h, title, sub="", fill="#f7edd8", stroke="#8a6a3a", tw=14, sw=12):
    t2 = f'<text x="{x+w/2}" y="{y+h/2+16}" text-anchor="middle" font-size="{sw}" fill="#5c564c" class="t">{sub}</text>' if sub else ""
    return f'''  <rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{fill}" stroke="{stroke}" stroke-width="1.5"/>
  <text x="{x+w/2}" y="{y+h/2+4- (8 if sub else 0)}" text-anchor="middle" font-size="{tw}" font-weight="700" class="t">{title}</text>
{t2}'''


def arrow(x1, y1, x2, y2, label="", color="#1c1915"):
    midy = (y1 + y2) / 2
    midx = (x1 + x2) / 2
    lab = f'<text x="{midx}" y="{midy-8}" text-anchor="middle" font-size="11" fill="#5c564c" class="m">{label}</text>' if label else ""
    return f'''  <defs><marker id="a{int(x1)}{int(y1)}" markerWidth="8" markerHeight="8" refX="7" refY="3" orient="auto"><path d="M0,0 L8,3 L0,6 Z" fill="{color}"/></marker></defs>
  <line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{color}" stroke-width="1.6" marker-end="url(#a{int(x1)}{int(y1)})"/>
{lab}'''


# 1 dual if
open(OUT / "b08_aresetn.svg", "w").write(svg(980, 340, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">错误：两套 svt_axi_if → slave 口 ARESETn=X</text>
{box(20,60,200,90,"VIP Master","front_if.master_if[0]","#f7edd8","#8a6a3a")}
{box(20,190,200,90,"VIP Slave env","盯 front_if.slave_if[0]","#f8d8d8","#b5471a")}
{box(390,60,220,90,"DUT llc_top","前端 AXI slave","#f8e6dc","#b5471a")}
{box(390,190,220,90,"DUT llc_top","后端 AXI master","#f8e6dc","#b5471a")}
{box(760,190,200,90,"真实 DDR VIP","接在 back_if","#e7f0ea","#1f4d3a")}
  <line x1="220" y1="105" x2="390" y2="105" stroke="#1c1915" stroke-width="1.6"/>
  <text x="305" y="96" text-anchor="middle" font-size="11" class="m">AW/AR 有驱动</text>
  <line x1="220" y1="235" x2="390" y2="235" stroke="#b5471a" stroke-width="1.6" stroke-dasharray="5 4"/>
  <text x="305" y="226" text-anchor="middle" font-size="11" fill="#b5471a" class="m">无人驱 aresetn</text>
  <line x1="610" y1="235" x2="760" y2="235" stroke="#1f4d3a" stroke-width="1.6"/>
  <text x="685" y="226" text-anchor="middle" font-size="11" fill="#1f4d3a" class="m">UVM 看不见</text>
  <text x="490" y="320" text-anchor="middle" font-size="13" fill="#b5471a" font-weight="700" class="t">系统 env 只认一套 vif → 每拍 signal_valid_aresetn FAIL</text>
''', "ARESETn X"))

# 1b fixed dual if
open(OUT / "b08_aresetn_fix.svg", "w").write(svg(980, 280, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">修复：合成一套 axi_if，master[0]+slave[0] 共用 aresetn</text>
{box(20,70,210,100,"VIP Master[0]","打 DUT 前端","#f7edd8","#8a6a3a")}
{box(385,70,210,100,"DUT llc_top","slave ← 核 / master → DDR","#f8e6dc","#b5471a")}
{box(750,70,210,100,"VIP Slave[0]","DDR 存储模型","#e7f0ea","#1f4d3a")}
  <line x1="230" y1="120" x2="385" y2="120" stroke="#1c1915" stroke-width="1.8"/>
  <line x1="595" y1="120" x2="750" y2="120" stroke="#1c1915" stroke-width="1.8"/>
  <text x="490" y="220" text-anchor="middle" font-size="13" class="t">tb_top 对 axi_if.master_if[0] 与 slave_if[0] 同时驱 aresetn</text>
''', "single axi_if"))

# 2 APB
open(OUT / "b09_apb.svg", "w").write(svg(980, 300, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">APB 读 INFO：clocking #1step 采到上一拍 0</text>
  <rect x="40" y="70" width="900" height="70" rx="8" fill="#efe8d8" stroke="#8a6a3a"/>
  <text x="80" y="100" font-size="13" class="t">T0 SETUP  PSEL=1 PENABLE=0</text>
  <text x="380" y="100" font-size="13" class="t">T1 ACCESS PENABLE=1  DUT 采样并更新 prdata</text>
  <text x="760" y="100" font-size="13" fill="#b5471a" font-weight="700" class="t">#1step 采到旧值 0</text>
  <path d="M80 160 L80 200 L360 200 L360 160" fill="none" stroke="#1c1915" stroke-width="1.4"/>
  <path d="M380 160 L380 230 L720 230 L720 160" fill="none" stroke="#b5471a" stroke-width="1.6"/>
  <text x="490" y="255" text-anchor="middle" font-size="13" fill="#1f4d3a" class="t">修复：ACCESS 后再等 negedge，NBA 之后采 prdata → INFO=07081004</text>
  <rect x="40" y="70" width="280" height="70" fill="none" stroke="#1c1915" stroke-dasharray="4 3"/>
''', "APB sample"))

# 3 qos
open(OUT / "b10_qos.svg", "w").write(svg(980, 300, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">Case 10 FATAL：VIP 约束 qos==0 与 sequence qos==8 冲突</text>
{box(40,70,280,120,"VIP 约束","awqos_enable==0 → qos 必须为 0","#f8d8d8","#b5471a")}
{box(650,70,280,120,"llc_seq_lib","write32/burst_rw 默认 qos=8","#f8e6dc","#b5471a")}
  <text x="490" y="130" text-anchor="middle" font-size="22" font-weight="700" fill="#b5471a" class="t">✗</text>
  <text x="490" y="160" text-anchor="middle" font-size="13" class="t">randomize() 失败</text>
  <text x="490" y="230" text-anchor="middle" font-size="13" class="m">Error-[CNST-CIF]  @ 59ns 第一笔写</text>
  <text x="490" y="270" text-anchor="middle" font-size="13" fill="#1f4d3a" class="t">修复：awqos_enable=1 / arqos_enable=1，保留 DUT demand=8</text>
''', "QoS constraint"))

# 4 awuser
open(OUT / "b11_awuser.svg", "w").write(svg(1000, 340, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">AWUSER 未使能 → lightest=X → mem_arb 三项全 X → fill 永不发出</text>
{box(20,60,180,80,"VIP Master","awuser_enable=0","#f8d8d8","#b5471a")}
{box(260,60,180,80,"AWUSER","恒为 X","#f8d8d8","#b5471a")}
{box(500,60,180,80,"DUT lightest","AWUSER[0] = X","#f8e6dc","#b5471a")}
{box(740,60,230,80,"llc_mem_arb","wb/demand/lite 请求全 X","#f8d8d8","#b5471a")}
{box(260,200,180,80,"Bank","停在 S_FILL_ISSUE","#f8e6dc","#b5471a")}
{box(500,200,180,80,"前端 FIFO","满 → WREADY=0","#f8e6dc","#b5471a")}
{box(740,200,230,80,"VIP Master","1000 拍 wait_for_wready FATAL","#f8d8d8","#b5471a")}
  <line x1="200" y1="100" x2="260" y2="100" stroke="#b5471a" stroke-width="1.6"/>
  <line x1="440" y1="100" x2="500" y2="100" stroke="#b5471a" stroke-width="1.6"/>
  <line x1="680" y1="100" x2="740" y2="100" stroke="#b5471a" stroke-width="1.6"/>
  <line x1="855" y1="140" x2="855" y2="200" stroke="#b5471a" stroke-width="1.4"/>
  <line x1="740" y1="240" x2="680" y2="240" stroke="#b5471a" stroke-width="1.4"/>
  <line x1="500" y1="240" x2="440" y2="240" stroke="#b5471a" stroke-width="1.4"/>
  <text x="500" y="320" text-anchor="middle" font-size="13" fill="#1f4d3a" class="t">修复：awuser_enable / aruser_enable = 1，并约束 addr_user</text>
''', "AWUSER X"))

# 5 vp24
open(OUT / "b13_vp24.svg", "w").write(svg(980, 280, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">VP24 误报：S_RESP 实际编码 13，断言写成 ≤12</text>
  <rect x="40" y="70" width="900" height="56" rx="8" fill="#e8ebf4" stroke="#4a5a8a"/>
  <text x="490" y="104" text-anchor="middle" font-size="13" class="m">S_IDLE=0  TAG=1 … INSTALL=12  RESP=13  (后来 MEM_WAIT=14)</text>
{box(80,160,240,70,"SVA 旧条件","state &lt;= 4'd12","#f8d8d8","#b5471a")}
{box(370,160,240,70,"合法 S_RESP","state == 13","#f8e6dc","#b5471a")}
{box(660,160,240,70,"日志","illegal state=13 / 0","#f8d8d8","#b5471a")}
  <text x="490" y="260" text-anchor="middle" font-size="13" fill="#1f4d3a" class="t">修复：上界改为 13，再随 S_MEM_WAIT 扩到 14；打印用 $sampled(state)</text>
''', "VP24 encoding"))

# 6 atomic
open(OUT / "b14_atomic.svg", "w").write(svg(980, 300, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">AXI5 AtomicLoad：AW+W+B+R，没有 AR</text>
  <rect x="40" y="70" width="110" height="50" rx="8" fill="#f7edd8" stroke="#8a6a3a"/>
  <text x="95" y="100" text-anchor="middle" font-size="13" font-weight="700" class="m">AW ATOP</text>
  <rect x="180" y="70" width="90" height="50" rx="8" fill="#f7edd8" stroke="#8a6a3a"/>
  <text x="225" y="100" text-anchor="middle" font-size="13" font-weight="700" class="m">W</text>
  <rect x="300" y="70" width="90" height="50" rx="8" fill="#e7f0ea" stroke="#1f4d3a"/>
  <text x="345" y="100" text-anchor="middle" font-size="13" font-weight="700" class="m">B</text>
  <rect x="420" y="70" width="110" height="50" rx="8" fill="#e8ebf4" stroke="#4a5a8a"/>
  <text x="475" y="100" text-anchor="middle" font-size="13" font-weight="700" class="m">R 旧值</text>
  <text x="620" y="100" font-size="13" fill="#b5471a" font-weight="700" class="t">没有 AR 通道</text>
  <text x="40" y="170" font-size="13" class="t">旧 SVA VP21：RLAST 必须有对应 AR → AtomicLoad 误报 underrun</text>
  <text x="40" y="200" font-size="13" class="t">旧 sequence：xact_type=WRITE → VIP 不收 R，rresp 为空</text>
  <text x="40" y="250" font-size="13" fill="#1f4d3a" class="t">修复：xact_type=ATOMIC + LOAD_ADD；VP21 对 AWATOP Load/Swap/Cmp 同样记 inflight</text>
''', "AtomicLoad channels"))

# 7 fp32
open(OUT / "b15_fp32.svg", "w").write(svg(980, 300, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">FP32 FADD 1.0+1.0：hidden bit 被算进尾数 → 结果 4.0</text>
  <rect x="40" y="70" width="900" height="80" rx="8" fill="#e8ebf4" stroke="#4a5a8a"/>
  <text x="490" y="105" text-anchor="middle" font-size="14" class="m">mant_n[26] = hidden    mant_n[25:3] = 23-bit fraction    [2] G  [1] R  [0] S</text>
  <text x="490" y="132" text-anchor="middle" font-size="12" fill="#5c564c" class="t">规格化后 hidden 在 bit26</text>
{box(80,180,360,70,"错误提取","m24 = {{1'b0, mant_n[26:2]}}  → 指数多偏 1","#f8d8d8","#b5471a")}
{box(540,180,360,70,"正确提取","m24 = {{1'b0, mant_n[26:3]}}  → 1+1=2.0","#e7f0ea","#1f4d3a")}
''', "FP32 mantissa"))

# 8 deadlock
open(OUT / "b16_deadlock.svg", "w").write(svg(1000, 360, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">TIMEOUT 13/14/19/24：DDR 单 outstanding 死锁</text>
{box(40,60,280,90,"Bank FILL / WB","发 mem_cmd 后回 S_IDLE","#f8e6dc","#b5471a")}
{box(360,60,280,90,"AXI Master","M_B → M_RSP 等 bank 收 rsp","#f7edd8","#8a6a3a")}
{box(680,60,280,90,"Bank IDLE","又发下一笔 mem_cmd","#f8d8d8","#b5471a")}
  <line x1="320" y1="105" x2="360" y2="105" stroke="#b5471a" stroke-width="1.6"/>
  <line x1="640" y1="105" x2="680" y2="105" stroke="#b5471a" stroke-width="1.6"/>
  <text x="500" y="180" text-anchor="middle" font-size="13" fill="#b5471a" font-weight="700" class="t">master 占着 outstanding；bank 只在 IDLE 收 mem_rsp → 互锁</text>
{box(80,220,380,90,"修复 1 need_rsp=0","line WB / posted WT：M_B 直接 M_IDLE","#e7f0ea","#1f4d3a")}
{box(540,220,380,90,"修复 2 S_MEM_WAIT","fill/IMM 发出后停 14，收完 rsp 再继续","#e7f0ea","#1f4d3a")}
''', "DDR deadlock"))

# 9 cross
open(OUT / "b18_cross.svg", "w").write(svg(980, 320, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">0x107C 起 8 字节：跨 128B 扇区，也跨 32B beat</text>
  <rect x="40" y="70" width="430" height="70" rx="8" fill="#f7edd8" stroke="#8a6a3a"/>
  <text x="255" y="100" text-anchor="middle" font-size="13" class="m">sector0  … 0x107C 0x107D 0x107E 0x107F</text>
  <text x="255" y="122" text-anchor="middle" font-size="11" fill="#5c564c" class="t">beat lane 0x1C..0x1F</text>
  <rect x="510" y="70" width="430" height="70" rx="8" fill="#e8ebf4" stroke="#4a5a8a"/>
  <text x="725" y="100" text-anchor="middle" font-size="13" class="m">sector1  0x1080 0x1081 0x1082 0x1083</text>
  <text x="725" y="122" text-anchor="middle" font-size="11" fill="#5c564c" class="t">下一 beat lane 0x00..0x03</text>
  <text x="40" y="180" font-size="13" class="t">旧 pack：addr[4:0]+i ≥ 32 被截掉，高 4 字节丢失</text>
  <text x="40" y="208" font-size="13" class="t">旧 split strobe：只按第一个 32B beat 切，后半扇区 strobe=0</text>
  <text x="40" y="250" font-size="13" fill="#1f4d3a" class="t">修复：lane=5'(addr[4:0]+i) 绕回；按每个字节 a=addr+i 的 a[7]/a[4:0] 填 strobe</text>
  <text x="40" y="290" font-size="13" class="t">wysiwyg_enable=1：VIP 按真实 byte lane 驱动，避免窄访问被右对齐</text>
''', "cross sector"))

# 10 is_valid
open(OUT / "b19_is_valid.svg", "w").write(svg(980, 340, f'''
  <text x="20" y="28" font-size="15" font-weight="700" class="t">Case 18：跨界原子必须未对齐，VIP is_valid 直接 FATAL</text>
{box(40,60,280,90,"激励","AtomicLoad 8B @ 0x107C","#f7edd8","#8a6a3a")}
{box(350,60,280,90,"VIP is_valid","原子地址必须按 size 对齐","#f8d8d8","#b5471a")}
{box(660,60,280,90,"DUT 设计","跨扇区原子 → SLVERR","#e7f0ea","#1f4d3a")}
  <text x="490" y="180" text-anchor="middle" font-size="13" fill="#b5471a" class="t">合法对齐的 8B 原子永远跨不过 128B 边界，所以必须注入非法地址</text>
{box(80,210,380,90,"llc_axi_master_xact","is_valid 临时对齐后仍返回 1","#e7f0ea","#1f4d3a")}
{box(520,210,380,90,"类定义顺序","必须在 send_rw 之前，否则编不过","#efe8d8","#8a6a3a")}
''', "is_valid override"))

print("wrote", len(list(OUT.glob("*.svg"))), "svgs")
