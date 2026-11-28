// -----------------------------------------------------------------------------
// llc_plru.sv
// Tree Pseudo-LRU for power-of-two ways (>=2).
// -----------------------------------------------------------------------------
module llc_plru #(
    parameter int unsigned NUM_WAYS = 16,
    parameter int unsigned NUM_SETS = 128
) (
    input  logic                         clk,
    input  logic                         rst_n,
    input  logic                         upd_v,
    input  logic [$clog2(NUM_SETS)-1:0]  upd_set,
    input  logic [$clog2(NUM_WAYS)-1:0]  upd_way,
    input  logic                         vic_v,
    input  logic [$clog2(NUM_SETS)-1:0]  vic_set,
    output logic [$clog2(NUM_WAYS)-1:0]  vic_way
);

  localparam int unsigned WAY_W = $clog2(NUM_WAYS);
  localparam int unsigned NODES = NUM_WAYS - 1;

  logic [NODES-1:0] tree [0:NUM_SETS-1];
  logic [NODES-1:0] t_upd;
  integer           s, node;
  logic [WAY_W-1:0] way_c;
  integer           vnode;

  always_comb begin
    integer lvl;
    t_upd = tree[upd_set];
    node  = 0;
    for (lvl = 0; lvl < WAY_W; lvl = lvl + 1) begin
      t_upd[node] = ~upd_way[WAY_W-1-lvl];
      if (upd_way[WAY_W-1-lvl] == 1'b0)
        node = 2 * node + 1;
      else
        node = 2 * node + 2;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (s = 0; s < NUM_SETS; s = s + 1)
        tree[s] <= '0;
    end else if (upd_v) begin
      tree[upd_set] <= t_upd;
    end
  end

  always_comb begin
    integer lvl;
    vnode = 0;
    way_c = '0;
    for (lvl = 0; lvl < WAY_W; lvl = lvl + 1) begin
      way_c[WAY_W-1-lvl] = tree[vic_set][vnode];
      if (tree[vic_set][vnode] == 1'b0)
        vnode = 2 * vnode + 1;
      else
        vnode = 2 * vnode + 2;
    end
    vic_way = vic_v ? way_c : '0;
  end

endmodule
