const std = @import("std");
const Io = std.Io;
const net = Io.net;
const linux = std.os.linux;

pub const port = 42069;

pub const shared = struct {
    pub const ClientMessageType = enum(u8) { data = 0, controller_down };

    pub const ServerMessageType = enum(u8) { shutdown = 0, status };

    pub const ClientMessageUnion = union(ClientMessageType) {
        data: ControllerData,
        controller_down: void,
    };

    pub const ControllerData = packed struct {
        buttons: packed struct {
            north: bool = false,
            east: bool = false,
            south: bool = false,
            west: bool = false,
        } = .{},
        d_pad: packed struct {
            up: bool = false,
            left: bool = false,
            right: bool = false,
            down: bool = false,
        } = .{},

        l1: bool = false, // left bumper
        l2: bool = false, // left trigger
        l3: bool = false, // left stick pressed in

        r1: bool = false, // right bumper
        r2: bool = false, // right trigger
        r3: bool = false, // right stick pressed in

        left_stick: packed struct {
            x: f32 = 0,
            y: f32 = 0,
        } = .{},

        right_stick: packed struct {
            x: f32 = 0,
            y: f32 = 0,
        } = .{},
        _pad: u2 = 0,

        pub fn format(
            self: @This(),
            writer: *std.Io.Writer,
        ) std.Io.Writer.Error!void {
            try writer.print(
                \\buttons:{0s}
                \\  north: {1}{0s}
                \\  east:  {2}{0s}
                \\  south: {3}{0s}
                \\  west:  {4}{0s}
                \\dpad:{0s}
                \\  up:    {5}{0s}
                \\  right: {6}{0s}
                \\  down:  {7}{0s}
                \\  left:  {8}{0s}
                \\L1: {9}{0s}
                \\L2: {10}{0s}
                \\L3: {11}{0s}
                \\R1: {12}{0s}
                \\R2: {13}{0s}
                \\R3: {14}{0s}
                \\Left Stick:{0s}
                \\  x: {15d}{0s}
                \\  y: {16d}{0s}
                \\Right Stick:{0s}
                \\  x: {17d}{0s}
                \\  y: {18d}{0s}
            ,
                .{
                    "\x1B[K",
                    self.buttons.north,
                    self.buttons.east,
                    self.buttons.south,
                    self.buttons.west,
                    self.d_pad.up,
                    self.d_pad.right,
                    self.d_pad.down,
                    self.d_pad.left,
                    self.l1,
                    self.l2,
                    self.l3,
                    self.r1,
                    self.r2,
                    self.r3,
                    self.left_stick.x,
                    self.left_stick.y,
                    self.right_stick.x,
                    self.right_stick.y,
                },
            );
        }
    };
};
