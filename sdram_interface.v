`timescale 1ns / 1ps

module sdram_interface(
	input clk,rst_n,
	input wire clk_vga,
	input wire rd_en,
	input wire sobel,
	input wire[9:0] data_count_camera_fifo,
	input wire[15:0] din,
	output wire rd_camera,
	input wire camera_frame_toggle,
	input wire vga_frame_toggle,
	output wire empty_fifo,
	output wire[15:0] dout,
	output wire sdram_clk,
	output wire sdram_cke,
	output wire sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n,
	output wire[11:0] sdram_addr,
	output wire[1:0] sdram_ba,
	output wire[1:0] sdram_dqm,
	inout[15:0] sdram_dq
    );

	localparam integer PAGE_WORDS = 256;
	localparam integer FRAME_PAGES = 1200;
	localparam integer RAW_BANK0_BASE = 0;
	localparam integer RAW_BANK1_BASE = FRAME_PAGES;
	localparam integer SOBEL_BASE = FRAME_PAGES * 2;
	localparam integer VGA_CRITICAL_WATERMARK = 128;
	localparam integer VGA_REFILL_WATERMARK = 256;

	localparam idle = 1'b0,
			   burst_op = 1'b1;
	localparam [1:0] OP_NONE  = 2'd0,
					 OP_RAW   = 2'd1,
					 OP_SOBEL = 2'd2,
					 OP_READ  = 2'd3;

	reg state_q=idle,state_d;
	reg rw,rw_en;
	reg[13:0] f_addr;
	reg[1:0] op_q=OP_NONE,op_d;

	reg[10:0] raw_page_q=11'd0,raw_page_d;
	reg[10:0] sobel_page_q=11'd0,sobel_page_d;
	reg[10:0] rd_page_q=11'd0,rd_page_d;

	reg raw_frame_valid_q=1'b0,raw_frame_valid_d;
	reg sobel_frame_valid_q=1'b0,sobel_frame_valid_d;
	reg raw_capture_bank_q=1'b0,raw_capture_bank_d;
	reg raw_display_bank_q=1'b0,raw_display_bank_d;
	reg raw_ready_bank_q=1'b0,raw_ready_bank_d;
	reg raw_ready_pending_q=1'b0,raw_ready_pending_d;
	reg prefer_sobel_q=1'b0,prefer_sobel_d;

	reg raw_align_seen_frame_q=1'b0,raw_align_seen_frame_d;
	reg raw_aligned_q=1'b0,raw_aligned_d;

	reg camera_frame_meta_q=1'b0,camera_frame_sync_q=1'b0,camera_frame_sync_prev_q=1'b0;

	wire[15:0] s2f_data;
	wire s2f_data_valid;
	wire controller_f2s_data_valid;
	wire ready;
	wire[9:0] data_count_w;
	wire[15:0] f2s_data;
	wire rd_camera_capture;
	wire rd_sobel;
	wire[7:0] sobel_data;
	wire[9:0] sobel_data_count;
	wire display_use_sobel;
	wire camera_frame_edge;
	wire drain_camera_fifo;
	wire raw_page_ready;
	wire sobel_page_ready;

	assign camera_frame_edge = camera_frame_sync_q ^ camera_frame_sync_prev_q;
	assign display_use_sobel = sobel && sobel_frame_valid_q;
	assign raw_page_ready = (data_count_camera_fifo >= PAGE_WORDS);
	assign sobel_page_ready = (sobel_data_count >= PAGE_WORDS);

	assign rd_camera_capture = controller_f2s_data_valid && (op_q == OP_RAW);
	assign drain_camera_fifo = !raw_aligned_q && (data_count_camera_fifo != 10'd0);
	assign rd_camera = rd_camera_capture || drain_camera_fifo;
	assign rd_sobel = controller_f2s_data_valid && (op_q == OP_SOBEL);
	assign f2s_data = (op_q == OP_SOBEL) ? {8'd0,sobel_data} : din;

	always @(posedge clk,negedge rst_n) begin
		if(!rst_n) begin
			state_q<=idle;
			op_q<=OP_NONE;
			raw_page_q<=11'd0;
			sobel_page_q<=11'd0;
			rd_page_q<=11'd0;
			raw_frame_valid_q<=1'b0;
			sobel_frame_valid_q<=1'b0;
			raw_capture_bank_q<=1'b0;
			raw_display_bank_q<=1'b0;
			raw_ready_bank_q<=1'b0;
			raw_ready_pending_q<=1'b0;
			prefer_sobel_q<=1'b0;
			raw_align_seen_frame_q<=1'b0;
			raw_aligned_q<=1'b0;
			camera_frame_meta_q<=1'b0;
			camera_frame_sync_q<=1'b0;
			camera_frame_sync_prev_q<=1'b0;
		end
		else begin
			state_q<=state_d;
			op_q<=op_d;
			raw_page_q<=raw_page_d;
			sobel_page_q<=sobel_page_d;
			rd_page_q<=rd_page_d;
			raw_frame_valid_q<=raw_frame_valid_d;
			sobel_frame_valid_q<=sobel_frame_valid_d;
			raw_capture_bank_q<=raw_capture_bank_d;
			raw_display_bank_q<=raw_display_bank_d;
			raw_ready_bank_q<=raw_ready_bank_d;
			raw_ready_pending_q<=raw_ready_pending_d;
			prefer_sobel_q<=prefer_sobel_d;
			raw_align_seen_frame_q<=raw_align_seen_frame_d;
			raw_aligned_q<=raw_aligned_d;
			camera_frame_meta_q<=camera_frame_toggle;
			camera_frame_sync_q<=camera_frame_meta_q;
			camera_frame_sync_prev_q<=camera_frame_sync_q;
		end
	end

	always @* begin
		state_d=state_q;
		op_d=op_q;
		raw_page_d=raw_page_q;
		sobel_page_d=sobel_page_q;
		rd_page_d=rd_page_q;
		raw_frame_valid_d=raw_frame_valid_q;
		sobel_frame_valid_d=sobel_frame_valid_q;
		raw_capture_bank_d=raw_capture_bank_q;
		raw_display_bank_d=raw_display_bank_q;
		raw_ready_bank_d=raw_ready_bank_q;
		raw_ready_pending_d=raw_ready_pending_q;
		prefer_sobel_d=prefer_sobel_q;
		raw_align_seen_frame_d=raw_align_seen_frame_q;
		raw_aligned_d=raw_aligned_q;
		f_addr=14'd0;
		rw=1'b0;
		rw_en=1'b0;

		if(!raw_aligned_q) begin
			if(camera_frame_edge)
				raw_align_seen_frame_d=1'b1;
			if(raw_align_seen_frame_q && (data_count_camera_fifo == 10'd0)) begin
				raw_aligned_d=1'b1;
				raw_page_d=11'd0;
				raw_capture_bank_d=1'b0;
				raw_display_bank_d=1'b0;
				raw_ready_bank_d=1'b0;
				raw_ready_pending_d=1'b0;
				prefer_sobel_d=1'b0;
				rd_page_d=11'd0;
			end
		end
		else begin
			case(state_q)
				idle: begin
					if(ready) begin
						if(raw_frame_valid_q && (data_count_w < VGA_CRITICAL_WATERMARK)) begin
							rw_en=1'b1;
							rw=1'b1;
							f_addr=(display_use_sobel ? SOBEL_BASE : (raw_display_bank_q ? RAW_BANK1_BASE : RAW_BANK0_BASE)) + rd_page_q;
							op_d=OP_READ;
							state_d=burst_op;
						end
						else if(raw_page_ready && (!prefer_sobel_q || !sobel_page_ready)) begin
							rw_en=1'b1;
							rw=1'b0;
							f_addr=(raw_capture_bank_q ? RAW_BANK1_BASE : RAW_BANK0_BASE) + raw_page_q;
							op_d=OP_RAW;
							state_d=burst_op;
						end
						else if(sobel_page_ready) begin
							rw_en=1'b1;
							rw=1'b0;
							f_addr=SOBEL_BASE + sobel_page_q;
							op_d=OP_SOBEL;
							state_d=burst_op;
						end
						else if(raw_frame_valid_q && (data_count_w < VGA_REFILL_WATERMARK)) begin
							rw_en=1'b1;
							rw=1'b1;
							f_addr=(display_use_sobel ? SOBEL_BASE : (raw_display_bank_q ? RAW_BANK1_BASE : RAW_BANK0_BASE)) + rd_page_q;
							op_d=OP_READ;
							state_d=burst_op;
						end
						else if(raw_page_ready) begin
							rw_en=1'b1;
							rw=1'b0;
							f_addr=(raw_capture_bank_q ? RAW_BANK1_BASE : RAW_BANK0_BASE) + raw_page_q;
							op_d=OP_RAW;
							state_d=burst_op;
						end
					end
				end

				burst_op: begin
					if(ready) begin
						state_d=idle;
						op_d=OP_NONE;
						case(op_q)
							OP_READ: begin
								if(rd_page_q == (FRAME_PAGES-1)) begin
									rd_page_d=11'd0;
									if(raw_ready_pending_q) begin
										raw_display_bank_d=raw_ready_bank_q;
										raw_ready_pending_d=1'b0;
									end
								end
								else begin
									rd_page_d=rd_page_q + 11'd1;
								end
							end

							OP_RAW: begin
								prefer_sobel_d=1'b1;
								if(raw_page_q == (FRAME_PAGES-1)) begin
									raw_page_d=11'd0;
									if(!raw_frame_valid_q) begin
										raw_display_bank_d=raw_capture_bank_q;
									end
									else begin
										raw_ready_bank_d=raw_capture_bank_q;
										raw_ready_pending_d=1'b1;
									end
									raw_frame_valid_d=1'b1;
									raw_capture_bank_d=!raw_capture_bank_q;
								end
								else begin
									raw_page_d=raw_page_q + 11'd1;
								end
							end

							OP_SOBEL: begin
								prefer_sobel_d=1'b0;
								if(sobel_page_q == (FRAME_PAGES-1)) begin
									sobel_page_d=11'd0;
									sobel_frame_valid_d=1'b1;
								end
								else begin
									sobel_page_d=sobel_page_q + 11'd1;
								end
							end
						endcase
					end
				end

				default: state_d=idle;
			endcase
		end
	end

	sdram_controller m0(
		.clk(clk),
		.rst_n(rst_n),
		.rw(rw),
		.rw_en(rw_en),
		.f_addr(f_addr),
		.f2s_data(f2s_data),
		.s2f_data(s2f_data),
		.s2f_data_valid(s2f_data_valid),
		.f2s_data_valid(controller_f2s_data_valid),
		.ready(ready),
		.s_clk(sdram_clk),
		.s_cke(sdram_cke),
		.s_cs_n(sdram_cs_n),
		.s_ras_n(sdram_ras_n),
		.s_cas_n(sdram_cas_n),
		.s_we_n(sdram_we_n),
		.s_addr(sdram_addr),
		.s_ba(sdram_ba),
		.LDQM(sdram_dqm[0]),
		.HDQM(sdram_dqm[1]),
		.s_dq(sdram_dq)
	);

	asyn_fifo #(.DATA_WIDTH(16),.FIFO_DEPTH_WIDTH(10)) m2
	(
		.rst_n(rst_n),
		.clk_write(clk),
		.clk_read(clk_vga),
		.write(s2f_data_valid),
		.read(rd_en),
		.data_write(s2f_data),
		.data_read(dout),
		.full(),
		.empty(empty_fifo),
		.data_count_w(data_count_w)
    );

	sobel_convolution m3
	(
		.clk(clk),
		.rst_n(rst_n),
		.din(din),
		.data_available(rd_camera_capture),
		.rd_fifo(rd_sobel),
		.rd_en(),
		.dout(sobel_data),
		.data_count_r(sobel_data_count)
    );

endmodule
