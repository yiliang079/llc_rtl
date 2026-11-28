// -----------------------------------------------------------------------------
// llc_mem_arb.sv
// QoS-aware DDR command arbiter:
//   1) writeback  2) demand fill / single-beat  3) lightest linefill
// -----------------------------------------------------------------------------
module llc_mem_arb (
    input  logic                       clk,
    input  logic                       rst_n,
    input  llc_pkg::llc_mem_cmd_t      cmd_i [llc_pkg::NUM_BANKS],
    input  logic [llc_pkg::NUM_BANKS-1:0] cmd_v,
    output logic [llc_pkg::NUM_BANKS-1:0] cmd_r,
    output llc_pkg::llc_mem_cmd_t      cmd_o,
    output logic                       cmd_v_o,
    input  logic                       cmd_r_i
);

  import llc_pkg::*;

  logic [NUM_BANKS-1:0] wb_req, dem_req, lite_req;
  logic [NUM_BANKS-1:0] wb_gnt, dem_gnt, lite_gnt, gnt;
  logic                 wb_v, dem_v, lite_v;
  logic [BANK_W-1:0]    wb_id, dem_id, lite_id, sel;

  always_comb begin
    for (int i = 0; i < NUM_BANKS; i++) begin
      wb_req[i]  = cmd_v[i] && !cmd_i[i].is_fill && !cmd_i[i].single_beat;
      lite_req[i]= cmd_v[i] &&  cmd_i[i].is_fill &&  cmd_i[i].lightest;
      dem_req[i] = cmd_v[i] && !lite_req[i] && !wb_req[i];
    end
  end

  llc_rr_arb #(.N(NUM_BANKS)) u_wb  (.clk(clk), .rst_n(rst_n), .req(wb_req),  .gnt(wb_gnt),  .gnt_v(wb_v),  .gnt_id(wb_id));
  llc_rr_arb #(.N(NUM_BANKS)) u_dem (.clk(clk), .rst_n(rst_n), .req(dem_req), .gnt(dem_gnt), .gnt_v(dem_v), .gnt_id(dem_id));
  llc_rr_arb #(.N(NUM_BANKS)) u_lt  (.clk(clk), .rst_n(rst_n), .req(lite_req),.gnt(lite_gnt),.gnt_v(lite_v),.gnt_id(lite_id));

  always_comb begin
    gnt     = '0;
    sel     = '0;
    cmd_v_o = 1'b0;
    cmd_o   = '0;
    if (wb_v) begin
      gnt     = wb_gnt;
      sel     = wb_id;
      cmd_v_o = 1'b1;
    end else if (dem_v) begin
      gnt     = dem_gnt;
      sel     = dem_id;
      cmd_v_o = 1'b1;
    end else if (lite_v) begin
      gnt     = lite_gnt;
      sel     = lite_id;
      cmd_v_o = 1'b1;
    end
    cmd_o = cmd_i[sel];
    for (int i = 0; i < NUM_BANKS; i++)
      cmd_r[i] = gnt[i] && cmd_r_i && cmd_v_o;
  end

endmodule
