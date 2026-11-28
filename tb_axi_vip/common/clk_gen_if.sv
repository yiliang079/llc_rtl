// -----------------------------------------------------------------------------
// clk_gen_if.sv
// 小数分频时钟产生器的配置口：TB 里 plusarg / test 都走这组信号。
// -----------------------------------------------------------------------------
interface clk_gen_if;

  // ---- 声明 -----------------------------------------------------------------
  logic        enable;
  logic [31:0] freq_hz;
  logic [6:0]  duty_pct;
  logic [6:0]  jitter_pct;
  logic [1:0]  jitter_mode;   // 0=off  1=周期/频率抖动  2=占空比抖动

  function automatic void set_default_tb();
    enable      = 1'b1;
    freq_hz     = 32'd500_000_000;   // 与旧 tb_top `#1ns` 半周期一致
    duty_pct    = 7'd50;
    jitter_pct  = 7'd0;
    jitter_mode = 2'd0;
  endfunction

  function automatic void set_1ghz_4nm(
      input logic [6:0] jp = 7'd0,
      input logic [1:0] jm = 2'd0,
      input logic [6:0] dy = 7'd50
  );
    enable      = 1'b1;
    freq_hz     = 32'd1_000_000_000;
    duty_pct    = dy;
    jitter_pct  = jp;
    jitter_mode = jm;
  endfunction

  // 运行中改频率 / 占空比 / 抖动。FINE_EDGE 每个输出周期重采样这些信号。
  function automatic void apply(
      input int unsigned hz,
      input logic [6:0]  duty = 7'd50,
      input logic [6:0]  jit  = 7'd0,
      input logic [1:0]  mode = 2'd0
  );
    freq_hz     = (hz == 0) ? 32'd1 : hz[31:0];
    duty_pct    = (duty > 7'd100) ? 7'd100 : duty;
    jitter_pct  = (jit  > 7'd100) ? 7'd100 : jit;
    jitter_mode = mode;
    enable      = 1'b1;
  endfunction

  function automatic void gate_off();
    enable = 1'b0;
  endfunction

  function automatic void gate_on();
    enable = 1'b1;
  endfunction

endinterface
