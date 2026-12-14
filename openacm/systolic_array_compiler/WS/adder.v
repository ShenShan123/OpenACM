`timescale 1ns/1ps
module CLA8bit (
    input  wire [7:0] A,
    input  wire [7:0] B,
    input  wire       Cin,
    output wire [7:0] Sum,
    output wire       Cout
);

    wire [7:0] P, G;
    wire [7:0] C;

    assign P = A ^ B;
    assign G = A & B;

    assign C[0] = G[0]
                | (P[0] & Cin);

    assign C[1] = G[1]
                | (P[1] & G[0])
                | (P[1] & P[0] & Cin);

    assign C[2] = G[2]
                | (P[2] & G[1])
                | (P[2] & P[1] & G[0])
                | (P[2] & P[1] & P[0] & Cin);

    assign C[3] = G[3]
                | (P[3] & G[2])
                | (P[3] & P[2] & G[1])
                | (P[3] & P[2] & P[1] & G[0])
                | (P[3] & P[2] & P[1] & P[0] & Cin);

    assign C[4] = G[4]
                | (P[4] & G[3])
                | (P[4] & P[3] & G[2])
                | (P[4] & P[3] & P[2] & G[1])
                | (P[4] & P[3] & P[2] & P[1] & G[0])
                | (P[4] & P[3] & P[2] & P[1] & P[0] & Cin);

    assign C[5] = G[5]
                | (P[5] & G[4])
                | (P[5] & P[4] & G[3])
                | (P[5] & P[4] & P[3] & G[2])
                | (P[5] & P[4] & P[3] & P[2] & G[1])
                | (P[5] & P[4] & P[3] & P[2] & P[1] & G[0])
                | (P[5] & P[4] & P[3] & P[2] & P[1] & P[0] & Cin);

    assign C[6] = G[6]
                | (P[6] & G[5])
                | (P[6] & P[5] & G[4])
                | (P[6] & P[5] & P[4] & G[3])
                | (P[6] & P[5] & P[4] & P[3] & G[2])
                | (P[6] & P[5] & P[4] & P[3] & P[2] & G[1])
                | (P[6] & P[5] & P[4] & P[3] & P[2] & P[1] & G[0])
                | (P[6] & P[5] & P[4] & P[3] & P[2] & P[1] & P[0] & Cin);

    assign C[7] = G[7]
                | (P[7] & G[6])
                | (P[7] & P[6] & G[5])
                | (P[7] & P[6] & P[5] & G[4])
                | (P[7] & P[6] & P[5] & P[4] & G[3])
                | (P[7] & P[6] & P[5] & P[4] & P[3] & G[2])
                | (P[7] & P[6] & P[5] & P[4] & P[3] & P[2] & G[1])
                | (P[7] & P[6] & P[5] & P[4] & P[3] & P[2] & P[1] & G[0])
                | (P[7] & P[6] & P[5] & P[4] & P[3] & P[2] & P[1] & P[0] & Cin);

    assign Sum  = P ^ {C[6:0], Cin};
    assign Cout = C[7];

endmodule

module CLA16bit (
    input  wire [15:0] A,
    input  wire [15:0] B,
    input  wire        Cin,
    output wire [15:0] Sum,
    output wire        Cout
);

    wire [15:0] P, G;
    wire [15:0] C;

    assign P = A ^ B;
    assign G = A & B;

    assign C[0] = G[0]
                | (P[0] & Cin);

    assign C[1] = G[1]
                | (P[1] & G[0])
                | ((&P[1:0]) & Cin);

    assign C[2] = G[2]
                | (P[2] & G[1])
                | ((&P[2:1]) & G[0])
                | ((&P[2:0]) & Cin);

    assign C[3] = G[3]
                | (P[3] & G[2])
                | ((&P[3:2]) & G[1])
                | ((&P[3:1]) & G[0])
                | ((&P[3:0]) & Cin);

    assign C[4] = G[4]
                | (P[4] & G[3])
                | ((&P[4:3]) & G[2])
                | ((&P[4:2]) & G[1])
                | ((&P[4:1]) & G[0])
                | ((&P[4:0]) & Cin);

    assign C[5] = G[5]
                | (P[5] & G[4])
                | ((&P[5:4]) & G[3])
                | ((&P[5:3]) & G[2])
                | ((&P[5:2]) & G[1])
                | ((&P[5:1]) & G[0])
                | ((&P[5:0]) & Cin);

    assign C[6] = G[6]
                | (P[6] & G[5])
                | ((&P[6:5]) & G[4])
                | ((&P[6:4]) & G[3])
                | ((&P[6:3]) & G[2])
                | ((&P[6:2]) & G[1])
                | ((&P[6:1]) & G[0])
                | ((&P[6:0]) & Cin);

    assign C[7] = G[7]
                | (P[7] & G[6])
                | ((&P[7:6]) & G[5])
                | ((&P[7:5]) & G[4])
                | ((&P[7:4]) & G[3])
                | ((&P[7:3]) & G[2])
                | ((&P[7:2]) & G[1])
                | ((&P[7:1]) & G[0])
                | ((&P[7:0]) & Cin);

    assign C[8] = G[8]
                | (P[8] & G[7])
                | ((&P[8:7]) & G[6])
                | ((&P[8:6]) & G[5])
                | ((&P[8:5]) & G[4])
                | ((&P[8:4]) & G[3])
                | ((&P[8:3]) & G[2])
                | ((&P[8:2]) & G[1])
                | ((&P[8:1]) & G[0])
                | ((&P[8:0]) & Cin);

    assign C[9] = G[9]
                | (P[9] & G[8])
                | ((&P[9:8]) & G[7])
                | ((&P[9:7]) & G[6])
                | ((&P[9:6]) & G[5])
                | ((&P[9:5]) & G[4])
                | ((&P[9:4]) & G[3])
                | ((&P[9:3]) & G[2])
                | ((&P[9:2]) & G[1])
                | ((&P[9:1]) & G[0])
                | ((&P[9:0]) & Cin);

    assign C[10] = G[10]
                 | (P[10] & G[9])
                 | ((&P[10:9]) & G[8])
                 | ((&P[10:8]) & G[7])
                 | ((&P[10:7]) & G[6])
                 | ((&P[10:6]) & G[5])
                 | ((&P[10:5]) & G[4])
                 | ((&P[10:4]) & G[3])
                 | ((&P[10:3]) & G[2])
                 | ((&P[10:2]) & G[1])
                 | ((&P[10:1]) & G[0])
                 | ((&P[10:0]) & Cin);

    assign C[11] = G[11]
                 | (P[11] & G[10])
                 | ((&P[11:10]) & G[9])
                 | ((&P[11:9]) & G[8])
                 | ((&P[11:8]) & G[7])
                 | ((&P[11:7]) & G[6])
                 | ((&P[11:6]) & G[5])
                 | ((&P[11:5]) & G[4])
                 | ((&P[11:4]) & G[3])
                 | ((&P[11:3]) & G[2])
                 | ((&P[11:2]) & G[1])
                 | ((&P[11:1]) & G[0])
                 | ((&P[11:0]) & Cin);

    assign C[12] = G[12]
                 | (P[12] & G[11])
                 | ((&P[12:11]) & G[10])
                 | ((&P[12:10]) & G[9])
                 | ((&P[12:9]) & G[8])
                 | ((&P[12:8]) & G[7])
                 | ((&P[12:7]) & G[6])
                 | ((&P[12:6]) & G[5])
                 | ((&P[12:5]) & G[4])
                 | ((&P[12:4]) & G[3])
                 | ((&P[12:3]) & G[2])
                 | ((&P[12:2]) & G[1])
                 | ((&P[12:1]) & G[0])
                 | ((&P[12:0]) & Cin);

    assign C[13] = G[13]
                 | (P[13] & G[12])
                 | ((&P[13:12]) & G[11])
                 | ((&P[13:11]) & G[10])
                 | ((&P[13:10]) & G[9])
                 | ((&P[13:9]) & G[8])
                 | ((&P[13:8]) & G[7])
                 | ((&P[13:7]) & G[6])
                 | ((&P[13:6]) & G[5])
                 | ((&P[13:5]) & G[4])
                 | ((&P[13:4]) & G[3])
                 | ((&P[13:3]) & G[2])
                 | ((&P[13:2]) & G[1])
                 | ((&P[13:1]) & G[0])
                 | ((&P[13:0]) & Cin);

    assign C[14] = G[14]
                 | (P[14] & G[13])
                 | ((&P[14:13]) & G[12])
                 | ((&P[14:12]) & G[11])
                 | ((&P[14:11]) & G[10])
                 | ((&P[14:10]) & G[9])
                 | ((&P[14:9]) & G[8])
                 | ((&P[14:8]) & G[7])
                 | ((&P[14:7]) & G[6])
                 | ((&P[14:6]) & G[5])
                 | ((&P[14:5]) & G[4])
                 | ((&P[14:4]) & G[3])
                 | ((&P[14:3]) & G[2])
                 | ((&P[14:2]) & G[1])
                 | ((&P[14:1]) & G[0])
                 | ((&P[14:0]) & Cin);

    assign C[15] = G[15]
                 | (P[15] & G[14])
                 | ((&P[15:14]) & G[13])
                 | ((&P[15:13]) & G[12])
                 | ((&P[15:12]) & G[11])
                 | ((&P[15:11]) & G[10])
                 | ((&P[15:10]) & G[9])
                 | ((&P[15:9]) & G[8])
                 | ((&P[15:8]) & G[7])
                 | ((&P[15:7]) & G[6])
                 | ((&P[15:6]) & G[5])
                 | ((&P[15:5]) & G[4])
                 | ((&P[15:4]) & G[3])
                 | ((&P[15:3]) & G[2])
                 | ((&P[15:2]) & G[1])
                 | ((&P[15:1]) & G[0])
                 | ((&P[15:0]) & Cin);

    assign Sum  = P ^ {C[14:0], Cin};
    assign Cout = C[15];

endmodule

module BrentKungAdder #(
    parameter WIDTH = 32
)(
    input  wire [WIDTH-1:0] A,
    input  wire [WIDTH-1:0] B,
    input  wire             Cin,
    output wire [WIDTH-1:0] Sum,
    output wire             Cout
);

    localparam LEVELS = $clog2(WIDTH);
    localparam STAGES = 2 * LEVELS;

    wire [WIDTH-1:0] P [0:STAGES];
    wire [WIDTH-1:0] G [0:STAGES];
    wire [WIDTH:0] C;

    assign P[0] = A ^ B;
    assign G[0] = A & B;

    genvar l, i;

    // Up-sweep
    generate
        for (l = 0; l < LEVELS; l = l + 1)
        begin : UP_STAGE

            for (i = 0; i < WIDTH; i = i + 1)
            begin : UP_BIT

                if ((i + 1) % (2 << l) == 0)
                begin
                    assign G[l+1][i] =
                        G[l][i] |
                        (P[l][i] & G[l][i-(1<<l)]);

                    assign P[l+1][i] =
                        P[l][i] & P[l][i-(1<<l)];
                end
                else begin
                    assign G[l+1][i] = G[l][i];
                    assign P[l+1][i] = P[l][i];
                end
            end
        end
    endgenerate

    // Down-sweep
    generate
        for (l = 0; l < LEVELS; l = l + 1)
        begin : DOWN_STAGE

            localparam D = 1 << (LEVELS-1-l);
            localparam S = LEVELS+l;

            for (i = 0; i < WIDTH; i = i + 1)
            begin : DOWN_BIT

                if ((i >= 3*D-1) &&
                    ((i-(3*D-1)) % (2*D) == 0))
                begin
                    assign G[S+1][i] =
                        G[S][i] |
                        (P[S][i] & G[S][i-D]);

                    assign P[S+1][i] =
                        P[S][i] & P[S][i-D];
                end
                else begin
                    assign G[S+1][i] = G[S][i];
                    assign P[S+1][i] = P[S][i];
                end
            end
        end
    endgenerate

    assign C[0] = Cin;

    generate
        for (i = 0; i < WIDTH; i = i + 1)
        begin : FINAL_SUM
            assign C[i+1] =
                G[STAGES][i] |
                (P[STAGES][i] & Cin);

            assign Sum[i] = P[0][i] ^ C[i];
        end
    endgenerate

    assign Cout = C[WIDTH];

endmodule
