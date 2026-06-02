const std = @import("std");
const Io = std.Io;
const net = Io.net;
const config = @import("config.zig");
const linux = std.os.linux;

pub fn main(init: std.process.Init) !void {
    // 0.0.0.0 represents any network
    const local_address: net.IpAddress = .{ .ip4 = .{ .bytes = .{ 0, 0, 0, 0 }, .port = config.port } };
    var socket = try local_address.bind(init.io, .{ .mode = .dgram, .protocol = .udp });
    defer socket.close(init.io);
    var current_client: ?net.IpAddress = null;
    _ = &current_client;
    while (true) {
        const message, const from = try captureMessage(init.io, &socket);
        _ = from;
        var lines_printed: u64 = 0;
        switch (message) {
            .data => |data| {
                std.debug.print("{f}\x1B[0K\n", .{data});
                lines_printed += 22;
            },
            .controller_down => {
                std.debug.print("No controller!\x1B[0K", .{});
                lines_printed += 1;
            },
        }
        // clear everything below
        std.debug.print("\x1B[0J", .{});

        // go up n lines
        std.debug.print("\x1B[{d}F", .{lines_printed});
    }
}

const CaptureMessageError = error{ NeworkingError, Timeout };
fn captureMessage(io: Io, socket: *net.Socket) CaptureMessageError!struct { config.shared.ClientMessageUnion, net.IpAddress } {
    var read_buf: [1024]u8 = @splat(0);

    const message = socket.receive(io, &read_buf) catch |err| switch (err) {
        error.Canceled => return CaptureMessageError.Timeout,
        else => return CaptureMessageError.NeworkingError,
    };

    var parsed_message: config.shared.ClientMessageUnion = undefined;

    const message_type: config.shared.ClientMessageType = @enumFromInt(std.mem.bigToNative(@typeInfo(config.shared.ClientMessageType).@"enum".tag_type, message.data[0]));

    switch (message_type) {
        .data => {
            parsed_message = .{ .data = networkParse(config.shared.ControllerData, message.data[1..]) };
        },
        .controller_down => {
            parsed_message = .controller_down;
        },
    }

    return .{ parsed_message, message.from };
}

pub fn networkParse(T: type, bytes: []const u8) T {
    const backing_int = @typeInfo(T).@"struct".backing_integer.?;
    const parsed_val: T = @bitCast(
        std.mem.bigToNative(
            backing_int,
            std.mem.bytesAsValue(
                backing_int,
                bytes,
            ).*,
        ),
    );
    return parsed_val;
}
