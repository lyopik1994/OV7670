`timescale 1ns / 1ps

module vga_interface(
	input wire clk,rst_n,
	input wire sobel,
	//asyn_fifo IO
	input wire empty_fifo,
	input wire[15:0] din,
	output wire clk_vga,
	output reg rd_en,
	input wire[7:0] threshold,
	output reg frame_toggle,
	//VGA output
	output reg vga_out_r,
	output reg vga_out_g,
	output reg vga_out_b,
	output wire vga_out_vs,vga_out_hs
    );
	 //FSM state declarations
	 localparam delay=0,
					idle=1,
					display=2;
					
	 reg[1:0] state_q,state_d;
	 wire[11:0] pixel_x,pixel_y;
	 wire clk_out;
	 wire edge_pixel;
	 //register operations
	 always @(posedge clk_out,negedge rst_n) begin
		if(!rst_n) begin
			state_q<=delay;
			frame_toggle<=1'b0;
		end
		else begin
			state_q<=state_d;
			if(pixel_x==12'd0 && pixel_y==12'd0)
				frame_toggle<=!frame_toggle;
		end
	 end
	 
	 //FSM next-state logic
	 always @* begin
	 state_d=state_q;
	 rd_en=0;
	 vga_out_r=0;
	 vga_out_g=0;
	 vga_out_b=0;
	 case(state_q)
		  delay: if(pixel_x==1 && pixel_y==1) state_d=idle; //delay of one frame(33ms) needed to start up the camera
			idle:  if(pixel_x==1 && pixel_y==0 && !empty_fifo) begin //wait for pixel-data coming from asyn_fifo 
							if(sobel) begin
								vga_out_r=edge_pixel;
								vga_out_g=edge_pixel;
								vga_out_b=edge_pixel;
							end
							else begin
								vga_out_r=din[15];
								vga_out_g=din[10];
								vga_out_b=din[4];
							end
							rd_en=1;	
							state_d=display;
					end
		display: if(pixel_x>=1 && pixel_x<=640 && pixel_y<480) begin //we will continue to read the asyn_fifo as long as current pixel coordinate is inside the visible screen(640x480) 
						if(sobel) begin
							vga_out_r=edge_pixel;
							vga_out_g=edge_pixel;
							vga_out_b=edge_pixel;
						end
						else begin
							vga_out_r=din[15];
							vga_out_g=din[10];
							vga_out_b=din[4];
						end
						rd_en=1;	
					end
			default: state_d=delay;
		endcase
	 end
	 
	 
	 
	assign edge_pixel=din[7:0]>threshold;
	assign clk_vga=clk_out;
	
	//module instantiations
	vga_core m0
	(
		.clk(clk_out), //clock must be 25MHz for 640x480
		.rst_n(rst_n),  
		.hsync(vga_out_hs),
		.vsync(vga_out_vs),
		.video_on(),
		.pixel_x(pixel_x),
		.pixel_y(pixel_y)
	);	

	dcm_25MHz	m1 (
	.inclk0 ( clk ),
	.c0 ( clk_out )
	);

	/*
	 dcm_25MHz m1 //clock for vga(620x480 60fps) 
   (// Clock in ports
    .clk(clk),      // IN
    // Clock out ports
    .clk_out(clk_out),     // OUT
    // Status and control signals
    .RESET(RESET),// IN
    .LOCKED(LOCKED));      // OUT
	*/


endmodule
