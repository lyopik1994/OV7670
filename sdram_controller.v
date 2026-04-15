`timescale 1ns / 1ps

module sdram_controller(
	//fpga to controller
	input wire clk,rst_n, //clk=100MHz for HY57V641620 on Omdazz board
	input wire rw, //1:read , 0:write
	input wire rw_en, //pulse high in idle state to start a burst operation
	input wire[13:0] f_addr, //13:2=row(12) , 1:0=bank(2)
	input wire[15:0] f2s_data, //fpga-to-sdram data
	output wire[15:0] s2f_data, //sdram-to-fpga data
	output wire s2f_data_valid, //asserts while burst-read data is valid
	output reg f2s_data_valid, //asserts while burst-write input must advance
	output reg ready, //1 if SDRAM is available for the next burst operation
	//controller to sdram
	output wire s_clk,
	output wire s_cke,
	output wire s_cs_n, s_ras_n, s_cas_n, s_we_n,
	output wire[11:0] s_addr,
	output wire[1:0] s_ba,
	output wire LDQM , HDQM,
	inout[15:0] s_dq
    );

	//HY57V641620: 4 banks x 1,048,576 x 16-bit, 4096 refresh cycles / 64ms.
	localparam integer PAGE_WORDS = 256;
	localparam integer POWERUP_DELAY_CYCLES = 16'd20000;   //200us @ 100MHz
	localparam integer REFRESH_INTERVAL_CYCLES = 11'd1562; //15.625us @ 100MHz

	//minimum timing specs in 100MHz clock cycles (10ns)
	localparam integer t_RP  = 16'd2; //20ns precharge
	localparam integer t_RC  = 16'd7; //66ns refresh to refresh / active to active
	localparam integer t_MRD = 16'd2; //2 cycles mode register set
	localparam integer t_RCD = 16'd2; //20ns active to read/write
	localparam integer t_WR  = 16'd2; //write recovery
	localparam integer t_CL  = 16'd3; //CAS latency = 3

	localparam [11:0] ADDR_ZERO = 12'd0;
	localparam [11:0] ADDR_PRECHARGE_ALL = 12'h400; //A10=1
	localparam [11:0] MODE_REG = 12'b000_0_00_011_0_111; //full-page, sequential, CL3

	//commands {cs_n, ras_n, cas_n, we_n}
	localparam[3:0] cmd_precharge = 4'b0010,
					 cmd_nop       = 4'b1111,
					 cmd_activate  = 4'b0011,
					 cmd_write     = 4'b0100,
					 cmd_read      = 4'b0101,
					 cmd_stop      = 4'b0110,
					 cmd_setmode   = 4'b0000,
					 cmd_refresh   = 4'b0001;

	//FSM states
	localparam[4:0] start           = 5'd0,
					 precharge_init  = 5'd1,
					 refresh_1       = 5'd2,
					 refresh_2       = 5'd3,
					 load_mode_reg   = 5'd4,
					 idle            = 5'd5,
					 refresh         = 5'd6,
					 read_cmd        = 5'd7,
					 read_data       = 5'd8,
					 read_stop       = 5'd9,
					 read_precharge  = 5'd10,
					 write_cmd       = 5'd11,
					 write_data      = 5'd12,
					 write_stop      = 5'd13,
					 write_precharge = 5'd14,
					 delay           = 5'd15;

	reg[4:0] state_q,state_d;
	reg[4:0] nxt_q,nxt_d;
	reg[3:0] cmd_q,cmd_d;
	reg[15:0] delay_ctr_q,delay_ctr_d;
	reg[10:0] refresh_ctr_q=0,refresh_ctr_d;
	reg refresh_flag_q,refresh_flag_d;
	reg[8:0] burst_index_q=0,burst_index_d;
	reg rw_q,rw_d;

	//buffered outputs
	reg[11:0] s_addr_q,s_addr_d;
	reg[1:0] s_ba_q,s_ba_d;
	reg[15:0] f2s_data_q,f2s_data_d;
	reg[15:0] s2f_data_q,s2f_data_d;
	reg tri_q,tri_d;

	//latched request/data state
	reg[13:0] f_addr_q,f_addr_d;
	reg s2f_data_valid_q,s2f_data_valid_d;

	//Keep the generated SDRAM clock pin behavior unchanged.
	oddr2_primitive oddr2_primitive_inst (
		.datain_h ( 1'b0 ),
		.datain_l ( 1'b1 ),
		.outclock ( clk ),
		.dataout ( s_clk )
	);

	always @(posedge clk,negedge rst_n) begin
		if(!rst_n) begin
			state_q<=start;
			nxt_q<=start;
			cmd_q<=cmd_nop;
			delay_ctr_q<=16'd0;
			refresh_ctr_q<=11'd0;
			refresh_flag_q<=1'b0;
			burst_index_q<=9'd0;
			rw_q<=1'b0;

			s_addr_q<=ADDR_ZERO;
			s_ba_q<=2'b00;
			f2s_data_q<=16'd0;
			s2f_data_q<=16'd0;
			tri_q<=1'b0;

			f_addr_q<=14'd0;
			s2f_data_valid_q<=1'b0;
		end
		else begin
			state_q<=state_d;
			nxt_q<=nxt_d;
			cmd_q<=cmd_d;
			delay_ctr_q<=delay_ctr_d;
			refresh_ctr_q<=refresh_ctr_d;
			refresh_flag_q<=refresh_flag_d;
			burst_index_q<=burst_index_d;
			rw_q<=rw_d;

			s_addr_q<=s_addr_d;
			s_ba_q<=s_ba_d;
			f2s_data_q<=f2s_data_d;
			s2f_data_q<=s2f_data_d;
			tri_q<=tri_d;

			f_addr_q<=f_addr_d;
			s2f_data_valid_q<=s2f_data_valid_d;
		end
	end

	always @* begin
		state_d=state_q;
		nxt_d=nxt_q;
		cmd_d=cmd_nop;
		delay_ctr_d=delay_ctr_q;
		refresh_ctr_d=refresh_ctr_q;
		refresh_flag_d=refresh_flag_q;
		burst_index_d=burst_index_q;
		rw_d=rw_q;
		ready=1'b0;

		s_addr_d=s_addr_q;
		s_ba_d=s_ba_q;
		f2s_data_d=f2s_data_q;
		s2f_data_d=s2f_data_q;
		tri_d=1'b0;
		s2f_data_valid_d=1'b0;
		f2s_data_valid=1'b0;
		f_addr_d=f_addr_q;

		//4096 refresh cycles in 64ms -> 15.625us between refreshes.
		if(refresh_ctr_q == (REFRESH_INTERVAL_CYCLES-1)) begin
			refresh_ctr_d=11'd0;
			refresh_flag_d=1'b1;
		end
		else begin
			refresh_ctr_d=refresh_ctr_q+11'd1;
		end

		case(state_q)
			delay: begin
				if(delay_ctr_q!=16'd0) begin
					delay_ctr_d=delay_ctr_q-16'd1;
				end
				if(delay_ctr_q<=16'd1) begin
					state_d=nxt_q;
				end
			end

			start: begin
				state_d=delay;
				nxt_d=precharge_init;
				delay_ctr_d=POWERUP_DELAY_CYCLES;
				s_addr_d=ADDR_ZERO;
				s_ba_d=2'b00;
			end

			precharge_init: begin
				state_d=delay;
				nxt_d=refresh_1;
				delay_ctr_d=t_RP-16'd1;
				cmd_d=cmd_precharge;
				s_addr_d=ADDR_PRECHARGE_ALL;
				s_ba_d=2'b00;
			end

			refresh_1: begin
				state_d=delay;
				nxt_d=refresh_2;
				delay_ctr_d=t_RC-16'd1;
				cmd_d=cmd_refresh;
			end

			refresh_2: begin
				state_d=delay;
				nxt_d=load_mode_reg;
				delay_ctr_d=t_RC-16'd1;
				cmd_d=cmd_refresh;
			end

			load_mode_reg: begin
				state_d=delay;
				nxt_d=idle;
				delay_ctr_d=t_MRD-16'd1;
				cmd_d=cmd_setmode;
				s_addr_d=MODE_REG;
				s_ba_d=2'b00;
			end

			idle: begin
				s_addr_d=ADDR_ZERO;
				s_ba_d=2'b00;
				if(refresh_flag_q) begin
					state_d=delay;
					nxt_d=refresh;
					delay_ctr_d=t_RP-16'd1;
					cmd_d=cmd_precharge;
					s_addr_d=ADDR_PRECHARGE_ALL;
					refresh_flag_d=1'b0;
				end
				else begin
					ready=1'b1;
					if(rw_en) begin
						f_addr_d=f_addr;
						rw_d=rw;
						burst_index_d=9'd0;
						state_d=delay;
						nxt_d=rw ? read_cmd : write_cmd;
						delay_ctr_d=t_RCD-16'd1;
						cmd_d=cmd_activate;
						s_addr_d=f_addr[13:2];
						s_ba_d=f_addr[1:0];
					end
				end
			end

			refresh: begin
				state_d=delay;
				nxt_d=idle;
				delay_ctr_d=t_RC-16'd1;
				cmd_d=cmd_refresh;
			end

			read_cmd: begin
				state_d=delay;
				nxt_d=read_data;
				delay_ctr_d=t_CL;
				cmd_d=cmd_read;
				s_addr_d=ADDR_ZERO;
				s_ba_d=f_addr_q[1:0];
			end

			read_data: begin
				s2f_data_d=s_dq;
				s2f_data_valid_d=1'b1;
				if(burst_index_q == (PAGE_WORDS-1)) begin
					state_d=read_stop;
				end
				else begin
					burst_index_d=burst_index_q+9'd1;
				end
			end

			read_stop: begin
				state_d=read_precharge;
				cmd_d=cmd_stop;
			end

			read_precharge: begin
				state_d=delay;
				nxt_d=idle;
				delay_ctr_d=t_RP-16'd1;
				cmd_d=cmd_precharge;
				s_addr_d=ADDR_PRECHARGE_ALL;
				s_ba_d=f_addr_q[1:0];
			end

			write_cmd: begin
				f2s_data_d=f2s_data;
				f2s_data_valid=1'b1;
				tri_d=1'b1;
				cmd_d=cmd_write;
				s_addr_d=ADDR_ZERO;
				s_ba_d=f_addr_q[1:0];
				if(PAGE_WORDS == 1) begin
					state_d=write_stop;
				end
				else begin
					state_d=write_data;
					burst_index_d=9'd1;
				end
			end

			write_data: begin
				f2s_data_d=f2s_data;
				f2s_data_valid=1'b1;
				tri_d=1'b1;
				if(burst_index_q == (PAGE_WORDS-1)) begin
					state_d=write_stop;
				end
				else begin
					burst_index_d=burst_index_q+9'd1;
				end
			end

			write_stop: begin
				cmd_d=cmd_stop;
				state_d=delay;
				nxt_d=write_precharge;
				delay_ctr_d=t_WR-16'd1;
			end

			write_precharge: begin
				state_d=delay;
				nxt_d=idle;
				delay_ctr_d=t_RP-16'd1;
				cmd_d=cmd_precharge;
				s_addr_d=ADDR_PRECHARGE_ALL;
				s_ba_d=f_addr_q[1:0];
			end

			default: begin
				state_d=start;
			end
		endcase
	end

	assign s_cs_n=cmd_q[3];
	assign s_ras_n=cmd_q[2];
	assign s_cas_n=cmd_q[1];
	assign s_we_n=cmd_q[0];
	assign s_cke=1'b1;
	assign LDQM=1'b0;
	assign HDQM=1'b0;
	assign s_addr=s_addr_q;
	assign s_ba=s_ba_q;
	assign s_dq=tri_q ? f2s_data_q : 16'hzzzz;
	assign s2f_data=s2f_data_q;
	assign s2f_data_valid=s2f_data_valid_q;

endmodule
