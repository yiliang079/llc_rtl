(function () {
  const pages = [
    { href: "index.html", title: "概述", group: "开始" },
    { href: "00_why.html", title: "00 设计目标", group: "设计" },
    { href: "00_perf.html", title: "00b 性能怎么测", group: "设计" },
    { href: "00_workload.html", title: "00c 业务负载", group: "设计" },
    { href: "01_architecture.html", title: "01 总体架构", group: "设计" },
    { href: "02_microarchitecture.html", title: "02 微架构与流水", group: "设计" },
    { href: "03_interface.html", title: "03 接口信号", group: "设计" },
    { href: "04_address_mapping.html", title: "04 地址映射", group: "设计" },
    { href: "05_protocol_atomics.html", title: "05 协议与原子", group: "设计" },
    { href: "05b_alu.html", title: "05b ALU 电路", group: "设计" },
    { href: "06_programming_model.html", title: "06 编程模型", group: "设计" },
    { href: "07_verification.html", title: "07 验证计划", group: "验证" },
    { href: "23_formal.html", title: "23 Formal / Jasper", group: "验证" },
    { href: "22_gate_io_delay.html", title: "22 IO delay 抽取", group: "验证" },
    { href: "24_gls_timing_risk.html", title: "24 后仿时序风险", group: "验证" },
    { href: "11_clk_gen.html", title: "11 时钟产生器", group: "验证" },
    { href: "10_debug_archive.html", title: "10 Debug 存档", group: "验证" },
    { href: "08_integration.html", title: "08 SoC 集成", group: "使用" },
    { href: "12_lint.html", title: "12 综合前检查", group: "综合" },
    { href: "09_synthesis.html", title: "09 DC 综合", group: "综合" },
    { href: "13_cts.html", title: "13 CTS 时钟树", group: "综合" },
    { href: "14_route.html", title: "14 布线过程", group: "综合" },
    { href: "15_pt.html", title: "15 PrimeTime", group: "综合" },
    { href: "16_sram_macro.html", title: "16 SRAM 宏", group: "宏版" },
    { href: "17_place_tsram.html", title: "17 Place 宏版", group: "宏版" },
    { href: "18_cts_tsram.html", title: "18 CTS 宏版", group: "宏版" },
    { href: "19_route_tsram.html", title: "19 布线 宏版", group: "宏版" },
    { href: "20_pt_tsram.html", title: "20 PT 宏版", group: "宏版" },
    { href: "21_incr_route_tsram.html", title: "21 增量 route_opt", group: "宏版" }
  ];

  const file = (location.pathname.split("/").pop() || "index.html").split("?")[0];
  const here = file === "" ? "index.html" : file;
  const idx = Math.max(0, pages.findIndex((p) => p.href === here));

  const nav = document.getElementById("nav");
  let lastGroup = "";
  pages.forEach((p) => {
    if (p.group !== lastGroup) {
      const sec = document.createElement("div");
      sec.className = "sec";
      sec.textContent = p.group;
      nav.appendChild(sec);
      lastGroup = p.group;
    }
    const a = document.createElement("a");
    a.href = p.href;
    a.textContent = p.title;
    if (p.href === here) a.className = "active";
    nav.appendChild(a);
  });

  enableNavGroups(nav);
  enableNavCollapse();

  const pager = document.getElementById("pager");
  if (pager) {
    const prev = pages[idx - 1];
    const next = pages[idx + 1];
    pager.innerHTML =
      (prev ? '<a href="' + prev.href + '">← ' + prev.title + "</a>" : "<span></span>") +
      (next ? '<a href="' + next.href + '">' + next.title + " →</a>" : "<span></span>");
  }

  enableFolds();
})();

function wrapHeadingFolds(root, selector, stopSel) {
  const heads = Array.from(root.querySelectorAll(selector)).filter((el) => {
    return el.parentElement === root;
  });
  heads.forEach((head) => {
    const wrap = document.createElement("section");
    wrap.className = "fold";
    root.insertBefore(wrap, head);
    wrap.appendChild(head);
    const body = document.createElement("div");
    body.className = "fold-body";
    while (wrap.nextSibling) {
      const n = wrap.nextSibling;
      if (n.nodeType === 1 && (n.matches(stopSel) || n.id === "pager")) break;
      body.appendChild(n);
    }
    wrap.appendChild(body);
    head.setAttribute("role", "button");
    head.setAttribute("tabindex", "0");
    head.setAttribute("aria-expanded", "true");
    const toggle = () => {
      const closed = wrap.classList.toggle("closed");
      head.setAttribute("aria-expanded", closed ? "false" : "true");
    };
    head.addEventListener("click", toggle);
    head.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        toggle();
      }
    });
  });
}

function openFoldFor(el) {
  let node = el;
  while (node) {
    if (node.classList && node.classList.contains("fold")) {
      node.classList.remove("closed");
      const head = node.querySelector(":scope > h2, :scope > h3");
      if (head) head.setAttribute("aria-expanded", "true");
    }
    node = node.parentElement;
  }
}

function enableFolds() {
  const main = document.querySelector("main");
  if (!main) return;

  wrapHeadingFolds(main, ":scope > h2", "h2, .pager, .fold");
  main.querySelectorAll(":scope > .fold > .fold-body").forEach((body) => {
    wrapHeadingFolds(body, ":scope > h3", "h3, h2, .pager, .fold");
  });

  const folds = main.querySelectorAll(".fold");
  if (!folds.length) return;

  const bar = document.createElement("div");
  bar.className = "fold-bar";
  bar.innerHTML =
    '<button type="button" data-fold="open">全部展开</button>' +
    '<button type="button" data-fold="close">全部收起</button>';
  const jump = main.querySelector(".jump");
  const lead = main.querySelector(".lead");
  const title = main.querySelector("h1.page");
  if (jump) jump.after(bar);
  else if (lead) lead.after(bar);
  else if (title) title.after(bar);
  else main.prepend(bar);

  bar.addEventListener("click", (e) => {
    const btn = e.target.closest("button[data-fold]");
    if (!btn) return;
    const close = btn.getAttribute("data-fold") === "close";
    folds.forEach((f) => {
      f.classList.toggle("closed", close);
      const head = f.querySelector(":scope > h2, :scope > h3");
      if (head) head.setAttribute("aria-expanded", close ? "false" : "true");
    });
  });

  const page = (location.pathname.split("/").pop() || "index.html").split("?")[0];
  if (page === "11_clk_gen.html" && !location.hash) {
    folds.forEach((f) => {
      f.classList.add("closed");
      const head = f.querySelector(":scope > h2, :scope > h3");
      if (head) head.setAttribute("aria-expanded", "false");
    });
  }

  document.querySelectorAll(".jump a[href^='#']").forEach((a) => {
    a.addEventListener("click", () => {
      const id = a.getAttribute("href").slice(1);
      const target = id ? document.getElementById(id) : null;
      if (target) openFoldFor(target);
    });
  });

  if (location.hash) {
    const target = document.getElementById(location.hash.slice(1));
    if (target) openFoldFor(target);
  }
}

function enableNavGroups(nav) {
  if (!nav) return;
  nav.querySelectorAll(".sec").forEach((sec) => {
    sec.setAttribute("role", "button");
    sec.setAttribute("tabindex", "0");
    const toggle = () => {
      const closed = sec.classList.toggle("closed");
      let n = sec.nextElementSibling;
      while (n && !n.classList.contains("sec")) {
        n.style.display = closed ? "none" : "";
        n = n.nextElementSibling;
      }
    };
    sec.addEventListener("click", toggle);
    sec.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        toggle();
      }
    });
  });
}

function enableNavCollapse() {
  const aside = document.querySelector("aside");
  if (!aside) return;
  const btn = document.createElement("button");
  btn.type = "button";
  btn.className = "nav-toggle";
  document.body.appendChild(btn);
  const key = "llc-docs-nav";
  const apply = (collapsed) => {
    document.body.classList.toggle("nav-collapsed", collapsed);
    btn.setAttribute("aria-expanded", collapsed ? "false" : "true");
    btn.title = collapsed ? "展开侧栏" : "收起侧栏";
    btn.setAttribute("aria-label", btn.title);
    try {
      localStorage.setItem(key, collapsed ? "1" : "0");
    } catch (e) {}
  };
  btn.addEventListener("click", () => {
    apply(!document.body.classList.contains("nav-collapsed"));
  });
  let start = false;
  try {
    start = localStorage.getItem(key) === "1";
  } catch (e) {}
  apply(start);
}
