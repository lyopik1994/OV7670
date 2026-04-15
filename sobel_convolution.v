`timescale 1ns / 1ps

module sobel_convolution(
	input wire clk,
	input wire rst_n,
	input wire[15:0] din,
	input wire data_available,
	input wire rd_fifo,
	output reg rd_en,
	output wire[7:0] dout,
	output wire[9:0] data_count_r
    );

	localparam init = 1'b0,
			   loop = 1'b1;

	reg state_q,state_d;
	reg signed[7:0] temp1_q,temp2_q,temp3_q;
	reg[10:0] pixel_counter_q,pixel_counter_d;
	reg first_line,second_line,third_line;
	reg we_1,we_2,we_3,we_4,we_5,we_6;
	reg signed[7:0] din_ram_x,din_ram_y;
	reg[9:0] addr_a_x,addr_a_y,addr_b_q,addr_b_d;
	reg write_q;
	reg[7:0] data_write_q;
	reg grad_valid_d;
	reg grad_valid_q;
	reg[7:0] grad_x_d;
	reg[7:0] grad_y_d;
	reg[7:0] grad_x_q;
	reg[7:0] grad_y_q;
	reg signed[8:0] x,y;

	wire[7:0] gray;
	wire signed[7:0] dout_1,dout_2,dout_3,dout_4,dout_5,dout_6;

	// Using the green channel as grayscale keeps the Sobel path shorter on Cyclone IV
	// while still preserving edge detail well enough for VGA display.
	assign gray = {din[10:5],2'b00};

	always @(posedge clk,negedge rst_n) begin
		if(!rst_n) begin
			temp1_q<=8'sd0;
			temp2_q<=8'sd0;
			temp3_q<=8'sd0;
			state_q<=init;
			pixel_counter_q<=11'd1920;
			addr_b_q<=10'd0;
			rd_en<=1'b0;
			write_q<=1'b0;
			data_write_q<=8'd0;
			grad_valid_q<=1'b0;
			grad_x_q<=8'd0;
			grad_y_q<=8'd0;
		end
		else begin
			state_q<=state_d;
			addr_b_q<=addr_b_d;
			pixel_counter_q<=pixel_counter_d;
			rd_en<=1'b0;
			grad_valid_q<=grad_valid_d;
			grad_x_q<=grad_x_d;
			grad_y_q<=grad_y_d;
			write_q<=grad_valid_q;
			data_write_q<=grad_x_q + grad_y_q;
			if(data_available) begin
				temp1_q<=gray;
				temp2_q<=temp1_q;
				temp3_q<=temp2_q;
				rd_en<=1'b1;
			end
		end
	end

	always @* begin
		pixel_counter_d=pixel_counter_q;
		if(data_available) begin
			if(pixel_counter_q==11'd1919 || pixel_counter_q==11'd1920)
				pixel_counter_d=11'd0;
			else
				pixel_counter_d=pixel_counter_q+11'd1;
		end
	end

	always @* begin
		we_1=1'b0;
		we_2=1'b0;
		we_3=1'b0;
		we_4=1'b0;
		we_5=1'b0;
		we_6=1'b0;
		din_ram_x=8'sd0;
		din_ram_y=8'sd0;
		addr_a_x=10'd0;
		addr_a_y=10'd0;

		if(data_available && pixel_counter_q!=11'd1920) begin
			if(first_line) begin
				we_1=1'b1;
				we_4=1'b1;
				addr_a_y=pixel_counter_q[9:0];
				addr_a_x=pixel_counter_q[9:0];
			end
			else if(second_line) begin
				we_2=1'b1;
				we_5=1'b1;
				addr_a_y=pixel_counter_q-11'd640;
				addr_a_x=pixel_counter_q-11'd640;
			end
			else if(third_line) begin
				we_3=1'b1;
				we_6=1'b1;
				addr_a_y=pixel_counter_q-11'd1280;
				addr_a_x=pixel_counter_q-11'd1280;
			end

			din_ram_y=temp1_q + temp2_q + temp3_q;
			din_ram_x=-temp3_q + temp1_q;
		end
	end

	always @* begin
		grad_valid_d=1'b0;
		grad_x_d=8'd0;
		grad_y_d=8'd0;
		x=9'sd0;
		y=9'sd0;
		addr_b_d=addr_b_q;
		state_d=state_q;

		case(state_q)
			init: begin
				if(pixel_counter_q==11'd0 && data_available) begin
					addr_b_d=10'd0;
					state_d=loop;
				end
			end
			loop: begin
				if(data_available) begin
					addr_b_d=pixel_counter_q[9:0];
					if(first_line) begin
						y=dout_1-dout_2;
					end
					else if(second_line) begin
						addr_b_d=pixel_counter_q-11'd640;
						y=dout_2-dout_3;
					end
					else if(third_line) begin
						addr_b_d=pixel_counter_q-11'd1280;
						y=dout_3-dout_1;
					end

					x=dout_4 + dout_5 + dout_6;
					if(x[8]) x=-x;
					if(y[8]) y=-y;
					grad_x_d=x[7:0];
					grad_y_d=y[7:0];
					grad_valid_d=1'b1;
				end
			end
			default: state_d=init;
		endcase
	end

	always @* begin
		first_line=1'b0;
		second_line=1'b0;
		third_line=1'b0;
		if(pixel_counter_q<=11'd639)
			first_line=1'b1;
		else if(pixel_counter_q<=11'd1279)
			second_line=1'b1;
		else if(pixel_counter_q<=11'd1919)
			third_line=1'b1;
	end

	dual_port_sync #(.ADDR_WIDTH(10), .DATA_WIDTH(8)) m0
	(
		.clk_r(clk),
		.clk_w(clk),
		.we(we_1),
		.din(din_ram_y),
		.addr_a(addr_a_y),
		.addr_b(addr_b_d),
		.dout(dout_1)
	);

	dual_port_sync #(.ADDR_WIDTH(10), .DATA_WIDTH(8)) m1
	(
		.clk_r(clk),
		.clk_w(clk),
		.we(we_2),
		.din(din_ram_y),
		.addr_a(addr_a_y),
		.addr_b(addr_b_d),
		.dout(dout_2)
	);

	dual_port_sync #(.ADDR_WIDTH(10), .DATA_WIDTH(8)) m2
	(
		.clk_r(clk),
		.clk_w(clk),
		.we(we_3),
		.din(din_ram_y),
		.addr_a(addr_a_y),
		.addr_b(addr_b_d),
		.dout(dout_3)
	);

	dual_port_sync #(.ADDR_WIDTH(10), .DATA_WIDTH(8)) m3
	(
		.clk_r(clk),
		.clk_w(clk),
		.we(we_4),
		.din(din_ram_x),
		.addr_a(addr_a_x),
		.addr_b(addr_b_d),
		.dout(dout_4)
	);

	dual_port_sync #(.ADDR_WIDTH(10), .DATA_WIDTH(8)) m4
	(
		.clk_r(clk),
		.clk_w(clk),
		.we(we_5),
		.din(din_ram_x),
		.addr_a(addr_a_x),
		.addr_b(addr_b_d),
		.dout(dout_5)
	);

	dual_port_sync #(.ADDR_WIDTH(10), .DATA_WIDTH(8)) m5
	(
		.clk_r(clk),
		.clk_w(clk),
		.we(we_6),
		.din(din_ram_x),
		.addr_a(addr_a_x),
		.addr_b(addr_b_d),
		.dout(dout_6)
	);

	asyn_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH_WIDTH(10)) m6
	(
		.rst_n(rst_n),
		.clk_write(clk),
		.clk_read(clk),
		.write(write_q),
		.read(rd_fifo),
		.data_write(data_write_q),
		.data_read(dout),
		.full(),
		.empty(),
		.data_count_r(data_count_r)
    );

endmodule
