`timescale 1ns / 1ps

module asyn_fifo
	#(
		parameter DATA_WIDTH=8,
					 FIFO_DEPTH_WIDTH=11  //total depth will then be 2**FIFO_DEPTH_WIDTH
	)
	(
	input wire rst_n,
	input wire clk_write,clk_read, //clock input from both domains
	input wire write,read, 
	input wire [DATA_WIDTH-1:0] data_write, //input FROM write clock domain
	output wire [DATA_WIDTH-1:0] data_read, //output TO read clock domain
	output wire full,empty, //full=sync to write domain clk , empty=sync to read domain clk
	output wire[FIFO_DEPTH_WIDTH-1:0] data_count_w,data_count_r //counts number of data left in fifo memory(sync to either write or read clk)
    );

	// Use the vendor async FIFO for robust clock-domain crossing on Cyclone IV.
	dcfifo #(
		.intended_device_family("Cyclone IV E"),
		.lpm_type("dcfifo"),
		.lpm_width(DATA_WIDTH),
		.lpm_widthu(FIFO_DEPTH_WIDTH),
		.lpm_numwords(1 << FIFO_DEPTH_WIDTH),
		.lpm_showahead("ON"),
		.overflow_checking("ON"),
		.underflow_checking("ON"),
		.read_aclr_synch("ON"),
		.rdsync_delaypipe(4),
		.write_aclr_synch("ON"),
		.wrsync_delaypipe(4),
		.use_eab("ON")
	) m0 (
		.aclr(!rst_n),
		.data(data_write),
		.rdclk(clk_read),
		.rdreq(read),
		.wrclk(clk_write),
		.wrreq(write),
		.q(data_read),
		.rdempty(empty),
		.rdusedw(data_count_r),
		.wrfull(full),
		.wrusedw(data_count_w)
	);

endmodule



	//inference template for dual port block ram
module dual_port_sync
	#(
		parameter ADDR_WIDTH=11, //2k by 8 dual port synchronous ram(16k block ram)
					 DATA_WIDTH=8
	)
	(
		input clk_r,
		input clk_w,
		input we, 
		input[DATA_WIDTH-1:0] din,
		input[ADDR_WIDTH-1:0] addr_a,addr_b, //addr_a for write, addr_b for read
		output[DATA_WIDTH-1:0] dout
	);
	
	reg[DATA_WIDTH-1:0] ram[2**ADDR_WIDTH-1:0];
	reg[ADDR_WIDTH-1:0] addr_b_q;
	
	always @(posedge clk_w) begin
		if(we) ram[addr_a]<=din;
	end
	always @(posedge clk_r) begin
		addr_b_q<=addr_b;	
	end
	assign dout=ram[addr_b_q];
	
endmodule

	
	
