`timescale 1ps/1ps
//=============================================================================
//  clk_gen_frac.sv
//  小数分频时钟产生器（NCO / 相位累加器）
//
//  输出频率  : freq_hz (Hz)
//  占空比    : duty_pct (0~100)
//  抖动      : jitter_pct (0~100)，jitter_mode
//                0 = 关闭
//                1 = 周期抖动（改 phase_inc，等价于 ±jitter_pct% 频率）
//                2 = 占空比抖动（改 duty_thr，±jitter_pct% 高电平）
//
//  FINE_EDGE = 1 (TB 默认)
//    用 Q32 算本周期的 period/high，再用 #delay 把边沿放到 ps 级。
//    不需要 4 GHz 参考时钟，仿真事件数与输出边沿数相当。
//  FINE_EDGE = 0
//    纯数字 NCO：clk 为参考时钟，clk_out 只在 ref 边沿变化。
//    边沿量子 = 1/REF_FREQ（4 GHz → 250 ps），适合对照综合/网表行为。
//=============================================================================
module clk_gen_frac #(
    parameter int unsigned ACC_W     = 32,
    parameter int unsigned REF_FREQ  = 32'd4_000_000_000,
    parameter bit          FINE_EDGE = 1'b1
)(
    input  logic        clk,          // FINE_EDGE=0 时的参考时钟；=1 时不使用
    input  logic        rst_n,
    input  logic        enable,
    input  logic [31:0] freq_hz,
    input  logic [6:0]  duty_pct,
    input  logic [6:0]  jitter_pct,
    input  logic [1:0]  jitter_mode,
    output logic        clk_out
);

    //-------------------------------------------------------------------------
    // 1. 基础相位增量 / 占空比阈值
    //    phase_inc = freq_hz / REF_FREQ × 2^ACC_W
    //    duty_thr  = duty_pct / 100     × 2^ACC_W
    //-------------------------------------------------------------------------
    logic [ACC_W-1:0] phase_inc_base;
    logic [ACC_W-1:0] duty_thr_base;
    logic [ACC_W-1:0] freq_jit_amp;
    logic [ACC_W-1:0] duty_jit_amp;

    localparam logic [63:0] ACC_MAX = (64'(1) << ACC_W) - 64'(1);

    always_comb begin
        logic [63:0] tmp;
        logic [31:0] f;
        logic [6:0]  d, j;
        f = (freq_hz == 32'd0) ? 32'd1 : freq_hz;
        d = (duty_pct > 7'd100) ? 7'd100 : duty_pct;
        j = (jitter_pct > 7'd100) ? 7'd100 : jitter_pct;

        tmp = (64'(f) << ACC_W) / 64'(REF_FREQ);
        if (tmp == 64'd0)       tmp = 64'd1;
        if (tmp > ACC_MAX)      tmp = ACC_MAX;
        phase_inc_base = ACC_W'(tmp);

        tmp = (64'(d) << ACC_W) / 64'd100;
        if (tmp == 64'd0 && d != 7'd0) tmp = 64'd1;
        if (tmp > ACC_MAX)             tmp = ACC_MAX;
        duty_thr_base = ACC_W'(tmp);

        tmp = (64'(phase_inc_base) * 64'(j)) / 64'd100;
        freq_jit_amp = ACC_W'(tmp);
        tmp = (64'(duty_thr_base) * 64'(j)) / 64'd100;
        duty_jit_amp = ACC_W'(tmp);
    end

    //-------------------------------------------------------------------------
    // 2. LFSR x^32+x^22+x^2+x+1 与均匀 [−amp,+amp] 偏移
    //-------------------------------------------------------------------------
    function automatic logic [31:0] lfsr_next(input logic [31:0] s);
        return {s[30:0], s[31] ^ s[21] ^ s[1] ^ s[0]};
    endfunction

    function automatic logic [ACC_W-1:0] add_signed_jitter(
        input logic [ACC_W-1:0] base_v,
        input logic [ACC_W-1:0] amp,
        input logic [31:0]      rnd
    );
        logic [ACC_W:0]          span, r;
        logic signed [ACC_W+2:0] s;
        logic signed [ACC_W+2:0] smax;
        if (amp == '0)
            return base_v;
        span = {amp, 1'b0} + 1'b1;          // 2*amp+1
        r    = rnd % span;                  // [0, 2*amp]
        s    = $signed({2'b00, r}) - $signed({2'b00, amp});
        s    = $signed({2'b00, base_v}) + s;
        if (s < 1)
            s = 1;
        smax = $signed({2'b00, {ACC_W{1'b1}}});
        if (s > smax)
            s = smax;
        return ACC_W'(s);
    endfunction

    function automatic real nco_period_ps(input logic [ACC_W-1:0] inc);
        real two_n, inc_r, tref;
        two_n = 2.0 ** ACC_W;
        inc_r = (inc == '0) ? 1.0 : real'(inc);
        tref  = 1.0e12 / real'(REF_FREQ);
        return two_n / inc_r * tref;
    endfunction

    //=========================================================================
    generate
    if (FINE_EDGE) begin : g_fine
        // clk 仅数字 NCO 模式使用
        logic unused_ref;
        assign unused_ref = clk;
        // 仿真边沿插值：每个输出周期在边界采样一次抖动，然后 #(high)/#(low)。
        logic [31:0]      lfsr_r;
        logic [ACC_W-1:0] inc_now, thr_now;
        real              period_ps, high_ps, low_ps;

        initial begin
            clk_out = 1'b0;
            lfsr_r  = 32'hDEAD_BEEF;
            wait (rst_n === 1'b1);
            forever begin
                if (!enable) begin
                    clk_out = 1'b0;
                    @(posedge enable or negedge rst_n);
                    if (!rst_n) begin
                        lfsr_r = 32'hDEAD_BEEF;
                        clk_out = 1'b0;
                        wait (rst_n === 1'b1);
                    end
                end else begin
                    inc_now = phase_inc_base;
                    thr_now = duty_thr_base;
                    if (jitter_mode == 2'd1)
                        inc_now = add_signed_jitter(phase_inc_base, freq_jit_amp, lfsr_r);
                    if (jitter_mode == 2'd2)
                        thr_now = add_signed_jitter(duty_thr_base, duty_jit_amp,
                                                    lfsr_r ^ 32'hA5A5_A5A5);
                    lfsr_r = lfsr_next(lfsr_r);

                    period_ps = nco_period_ps(inc_now);
                    high_ps   = period_ps * (real'(thr_now) / (2.0 ** ACC_W));
                    if (high_ps < 0.001)
                        high_ps = 0.001;
                    if (high_ps > period_ps - 0.001)
                        high_ps = period_ps - 0.001;
                    low_ps = period_ps - high_ps;

                    fork
                        begin
                            clk_out = 1'b1;
                            #(high_ps * 1ps);
                            clk_out = 1'b0;
                            #(low_ps * 1ps);
                        end
                        begin
                            wait (!rst_n || !enable);
                        end
                    join_any
                    disable fork;
                    if (!rst_n || !enable)
                        clk_out = 1'b0;
                    if (!rst_n) begin
                        lfsr_r = 32'hDEAD_BEEF;
                        wait (rst_n === 1'b1);
                    end
                end
            end
        end
    end else begin : g_nco
        // 可综合数字 NCO：边沿锁在 ref clk 上。
        logic [31:0]      lfsr;
        logic [ACC_W-1:0] phase_acc, phase_inc_eff, duty_thr_eff;
        logic [ACC_W:0]   phase_sum;
        logic             overflow;

        assign phase_sum = {1'b0, phase_acc} + {1'b0, phase_inc_eff};
        assign overflow  = phase_sum[ACC_W];

        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                lfsr          <= 32'hDEAD_BEEF;
                phase_acc     <= '0;
                phase_inc_eff <= phase_inc_base;
                duty_thr_eff  <= duty_thr_base;
            end else if (!enable) begin
                lfsr          <= 32'hDEAD_BEEF;
                phase_acc     <= '0;
                phase_inc_eff <= phase_inc_base;
                duty_thr_eff  <= duty_thr_base;
            end else begin
                phase_acc <= phase_sum[ACC_W-1:0];
                lfsr      <= lfsr_next(lfsr);
                if (overflow) begin
                    if (jitter_mode == 2'd1)
                        phase_inc_eff <= add_signed_jitter(phase_inc_base, freq_jit_amp, lfsr);
                    else
                        phase_inc_eff <= phase_inc_base;
                    if (jitter_mode == 2'd2)
                        duty_thr_eff <= add_signed_jitter(duty_thr_base, duty_jit_amp,
                                                          lfsr_next(lfsr) ^ 32'hA5A5_A5A5);
                    else
                        duty_thr_eff <= duty_thr_base;
                end
            end
        end

        assign clk_out = enable && rst_n && (phase_acc < duty_thr_eff);
    end
    endgenerate

endmodule
