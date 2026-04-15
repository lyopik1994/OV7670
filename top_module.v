`timescale 1ns / 1ps

module top_module(
	input wire clk,rst_n,
	input wire[3:0] key, //key[0]=threshold+, key[1]=threshold-, key[2]=toggle raw/sobel, key[3]=unused
	//camera pinouts
	input wire cmos_pclk,cmos_href,cmos_vsync,
	input wire[7:0] cmos_db,
	inout cmos_sda,cmos_scl, 
	output wire cmos_rst_n, cmos_pwdn, cmos_xclk,
	//Debugging
	output[3:0] led, 
	//controller to sdram
	output wire sdram_clk,
	output wire sdram_cke, 
	output wire sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n, 
	output wire[11:0] sdram_addr,
	output wire[1:0] sdram_ba, 
	output wire[1:0] sdram_dqm, 
	inout[15:0] sdram_dq,
	//VGA output
	output wire vga_out_r,
	output wire vga_out_g,
	output wire vga_out_b,
	output wire vga_out_vs,vga_out_hs
    );
	 
	 wire[9:0] data_count_r;
	 wire[15:0] dout,din;
	 wire clk_sdram;
	 wire empty_fifo;
	 wire clk_vga;
	 wire rd_en;
	 wire camera_rd_en;
	 wire key0_tick,key1_tick,key2_tick;
	 wire camera_frame_toggle;
	 wire vga_frame_toggle;
	 wire rst_sys_n;
	 reg[19:0] por_count_q=20'd0;
	 reg por_done_q=1'b0;
	 reg[7:0] threshold_q=8'd32;
	 reg sobel_q=1'b0;

	 assign rst_sys_n = rst_n && por_done_q;

	always @(posedge clk,negedge rst_n) begin
		if(!rst_n) begin
			por_count_q<=20'd0;
			por_done_q<=1'b0;
		end
		else if(!por_done_q) begin
			por_count_q<=por_count_q+20'd1;
			if(&por_count_q)
				por_done_q<=1'b1;
		end
	end

	always @(posedge clk,negedge rst_sys_n) begin
		if(!rst_sys_n) begin
			threshold_q<=8'd32;
			sobel_q<=1'b0;
		end
		else begin
			if(key0_tick)
				threshold_q<=threshold_q+8'd1;
			if(key1_tick)
				threshold_q<=threshold_q-8'd1;
			if(key2_tick)
				sobel_q<=!sobel_q;
		end
	end


	camera_interface m0 //control logic for retrieving data from camera, storing data to asyn_fifo, and  sending data to sdram
	(
		.clk(clk),
		.clk_100(clk_sdram),
		.rst_n(rst_sys_n),
		.key(4'b1111),
		//asyn_fifo IO
		.rd_en(camera_rd_en),
		.data_count_r(data_count_r),
		.dout(dout),
		.frame_toggle(camera_frame_toggle),
		//camera pinouts
		.cmos_pclk(cmos_pclk),
		.cmos_href(cmos_href),
		.cmos_vsync(cmos_vsync),
		.cmos_db(cmos_db),
		.cmos_sda(cmos_sda),
		.cmos_scl(cmos_scl), 
		.cmos_rst_n(cmos_rst_n),
		.cmos_pwdn(cmos_pwdn),
		.cmos_xclk(cmos_xclk),
		//Debugging
		.led(led)
    );
	 
	 sdram_interface m1 //control logic for writing the pixel-data from camera to sdram and reading pixel-data from sdram to vga
	 (
		.clk(clk_sdram),
		.rst_n(rst_sys_n),
		//asyn_fifo IO
		.clk_vga(clk_vga),
		.rd_en(rd_en),
		.sobel(sobel_q),
		.data_count_camera_fifo(data_count_r),
		.din(dout),
		.rd_camera(camera_rd_en),
		.camera_frame_toggle(camera_frame_toggle),
		.vga_frame_toggle(vga_frame_toggle),
		.empty_fifo(empty_fifo),
		.dout(din),
		//controller to sdram
		.sdram_cke(sdram_cke), 
		.sdram_cs_n(sdram_cs_n),
		.sdram_ras_n(sdram_ras_n),
		.sdram_cas_n(sdram_cas_n),
		.sdram_we_n(sdram_we_n), 
		.sdram_addr(sdram_addr),
		.sdram_ba(sdram_ba), 
		.sdram_dqm(sdram_dqm),
		.sdram_dq(sdram_dq)
    );
	 
	 vga_interface m2 //control logic for retrieving data from sdram, storing data to asyn_fifo, and sending data to vga
	 (
		.clk(clk),
		.rst_n(rst_sys_n),
		.sobel(sobel_q),
		//asyn_fifo IO
		.empty_fifo(empty_fifo),
		.din(din),
		.clk_vga(clk_vga),
		.rd_en(rd_en),
		.threshold(threshold_q),
		.frame_toggle(vga_frame_toggle),
		//VGA output
		.vga_out_r(vga_out_r),
		.vga_out_g(vga_out_g),
		.vga_out_b(vga_out_b),
		.vga_out_vs(vga_out_vs),
		.vga_out_hs(vga_out_hs)
    );

	debounce_explicit m3
	(
		.clk(clk),
		.rst_n(rst_sys_n),
		.sw({!key[0]}),
		.db_level(),
		.db_tick(key0_tick)
    );

	debounce_explicit m4
	(
		.clk(clk),
		.rst_n(rst_sys_n),
		.sw({!key[1]}),
		.db_level(),
		.db_tick(key1_tick)
    );

	debounce_explicit m5
	(
		.clk(clk),
		.rst_n(rst_sys_n),
		.sw({!key[2]}),
		.db_level(),
		.db_tick(key2_tick)
    );
	 
	 
	/*
	//ERROR APPEARS IF ODDR2 IS ROUTED INSIDE THE FPGA INSTEAD OF BEING DIRECTLY CONNECTED TO OUTPUT (so we bring this outside)
	 ODDR2#(.DDR_ALIGNMENT("NONE"), .INIT(1'b0),.SRTYPE("SYNC")) oddr2_primitive
	 (
		.D0(1'b0),
		.D1(1'b1),
		.C0(clk_sdram),
		.C1(~clk_sdram),
		.CE(1'b1),
		.R(1'b0),
		.S(1'b0),
		.Q(sdram_clk)
	);
	*/
	oddr2_primitive	oddr2_primitive_inst (
	.datain_h ( 1'b0 ),
	.datain_l ( 1'b1 ),
	.outclock ( clk_sdram ),
	.dataout ( sdram_clk )
	);


	dcm_133MHz	m6 (
	.inclk0 ( clk ),
	.c0 ( clk_sdram )
	);

	/*
	//SDRAM clock
	dcm_165MHz m3
   (// Clock in ports
    .clk(clk),      // IN
    // Clock out ports
    .clk_sdram(clk_sdram),     // OUT
    // Status and control signals
    .RESET(RESET),// IN
    .LOCKED(LOCKED));      // OUT
	*/


endmodule
