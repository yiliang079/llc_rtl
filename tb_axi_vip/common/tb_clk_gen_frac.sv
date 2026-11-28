`timescale 1ps/1ps
//=============================================================================
//  tb_clk_gen_frac.sv
//  独立于 AXI VIP 的时钟产生器自测：FINE_EDGE 四场景 + 数字 NCO 对照。
//  运行：  cd tb_axi_vip && make clk_tb
//=============================================================================
module tb_clk_gen_frac;

    // ---- 声明：配置 ---------------------------------------------------------
    logic        rst_n;
    logic        enable;
    logic [31:0] freq_hz;
    logic [6:0]  duty_pct, jitter_pct;
    logic [1:0]  jitter_mode;
    // ---- 声明：时钟 ---------------------------------------------------------
    logic        clk_fine;
    logic        ref_clk;
    logic        clk_nco;

    clk_gen_frac #(
        .ACC_W     (32),
        .REF_FREQ  (32'd4_000_000_000),
        .FINE_EDGE (1'b1)
    ) u_fine (
        .clk(1'b0), .rst_n(rst_n), .enable(enable),
        .freq_hz(freq_hz), .duty_pct(duty_pct),
        .jitter_pct(jitter_pct), .jitter_mode(jitter_mode),
        .clk_out(clk_fine)
    );

    initial ref_clk = 1'b0;
    always #125 ref_clk = ~ref_clk;   // 4 GHz

    clk_gen_frac #(
        .ACC_W     (32),
        .REF_FREQ  (32'd4_000_000_000),
        .FINE_EDGE (1'b0)
    ) u_nco (
        .clk(ref_clk), .rst_n(rst_n), .enable(enable),
        .freq_hz(freq_hz), .duty_pct(duty_pct),
        .jitter_pct(jitter_pct), .jitter_mode(jitter_mode),
        .clk_out(clk_nco)
    );

    time t_rise, t_prev, t_fall;
    int  n_period;
    real period_ps, high_ps;

    initial begin
        t_rise = 0; t_prev = 0; n_period = 0;
    end

    always @(posedge clk_fine) begin
        t_prev = t_rise;
        t_rise = $time;
        if (t_prev > 0) begin
            period_ps = real'(t_rise - t_prev);
            n_period  = n_period + 1;
            $display("[%0t] FINE period=%0.4f ps  jitter=%0.4f ps  n=%0d",
                     $time, period_ps, period_ps - 1000.0, n_period);
        end
    end

    always @(negedge clk_fine) begin
        t_fall  = $time;
        high_ps = real'(t_fall - t_rise);
        if (t_rise > 0)
            $display("           duty=%0.4f ps (%0.2f%%)",
                     high_ps, (period_ps > 0.0) ? high_ps / period_ps * 100.0 : 0.0);
    end

    task automatic scene(string name);
        enable = 0;
        rst_n  = 0;
        n_period = 0;
        t_prev = 0;
        t_rise = 0;
        #500;
        $display("\n=== %s ===", name);
        rst_n  = 1;
        enable = 1;
    endtask

    initial begin
        rst_n = 0; enable = 0;
        freq_hz = 32'd1_000_000_000;
        duty_pct = 7'd50; jitter_pct = 7'd0; jitter_mode = 2'd0;

        scene("1 FINE 1 GHz 50% no jitter");
        #10000;

        duty_pct = 7'd25;
        scene("2 FINE 1 GHz 25% duty");
        #10000;

        duty_pct    = 7'd50;
        jitter_mode = 2'd1;
        jitter_pct  = 7'd10;
        scene("3 FINE 1 GHz +/-10% period jitter");
        #12000;

        jitter_mode = 2'd2;
        jitter_pct  = 7'd20;
        scene("4 FINE 1 GHz +/-20% duty jitter");
        #12000;

        jitter_mode = 2'd0;
        jitter_pct  = 7'd0;
        freq_hz     = 32'd1_100_000_000;
        scene("5 FINE 1.1 GHz fractional");
        #10000;

        $finish;
    end

    initial begin
        $dumpfile("clk_gen_frac.vcd");
        $dumpvars(0, tb_clk_gen_frac);
    end

endmodule
