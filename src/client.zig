const std = @import("std");
const Io = std.Io;
const net = Io.net;
const config = @import("config.zig");
const linux = std.os.linux;
const Controller = @import("controller.zig").Controller;
const log = std.log;

// a controller being unplugged is not handled properly yet by zig so this is here to shut it up
// otherwise it will give a useless stack trace because an errno is not being handled correctly
pub const std_options: std.Options = .{ .unexpected_error_tracing = false };

const State = enum(u8) { find_controllers = 0, connect_to_server, send_data, recover_controlers };

pub fn main(init: std.process.Init) !void {
    if (init.minimal.args.vector.len != 2) {
        std.debug.print("The ip address or ssh config name of the server must be provided, (e.g. '10.0.0.93' or 'jetson')\n", .{});
        return;
    }
    const server_address: net.IpAddress = determine_address: {
        const attempt_parse = net.IpAddress.parse(std.mem.span(init.minimal.args.vector[1]), config.port);
        if (attempt_parse) |parsed| {
            break :determine_address parsed;
        } else |_| {
            // this is running `ssh -G <name> | grep -i '^hostname' | awk {print $2}`
            var ssh_cmd = try std.process.spawn(init.io, .{ .argv = &.{ "ssh", "-G", std.mem.span(init.minimal.args.vector[1]) }, .stdout = .pipe });
            var grep_cmd = try std.process.spawn(init.io, .{ .argv = &.{ "grep", "-i", "^hostname " }, .stdin = .{ .file = ssh_cmd.stdout.? }, .stdout = .pipe });
            var awk_cmd = try std.process.spawn(init.io, .{ .argv = &.{ "awk", "{print $2}" }, .stdin = .{ .file = grep_cmd.stdout.? }, .stdout = .pipe });

            var ipaddr: [1024]u8 = @splat(0);
            // substract one to account for newline
            const len = try awk_cmd.stdout.?.readStreaming(init.io, &.{&ipaddr}) - 1;

            _ = try ssh_cmd.wait(init.io);
            _ = try grep_cmd.wait(init.io);
            _ = try awk_cmd.wait(init.io);

            break :determine_address try net.IpAddress.parse(ipaddr[0..len], config.port);
        }
    };

    var socket: net.Socket = try createSocket(init.io, server_address);
    defer socket.close(init.io);

    var controller: ?Controller = try .findController(init.io);
    defer if (controller) |con| {
        con.close(init.io);
    };

    while (true) {
        var lines_printed: u64 = 0;

        if (controller) |*con| {
            std.debug.print("Found controller: {s}\x1B[0K\n", .{con.name});
            lines_printed += 1;
            std.debug.print("{f}\x1B[0K\n", .{con.data});
            lines_printed += 23;
            var read_future = try init.io.concurrent(Controller.readFromController, .{
                con, init.io,
            });

            try init.io.sleep(.fromMilliseconds(100), .awake);

            read_future.cancel(init.io) catch |err| switch (err) {
                error.ControllerDisconected => {
                    controller = null;
                },
                error.UnexpectedReadingError => {
                    @panic("An unexpected Error Occured while reading from the controller\n");
                },
            };
        } else {
            std.debug.print("Warning: No Controller Connected\x1B[0K\n", .{});
            lines_printed += 1;
            var find_future = try init.io.concurrent(Controller.findController, .{
                init.io,
            });

            try init.io.sleep(.fromMilliseconds(100), .awake);

            controller = try find_future.cancel(init.io);
        }

        const message: config.shared.ClientMessageUnion = determine_message: {
            if (controller) |con| {
                break :determine_message .{ .data = con.data };
            } else {
                break :determine_message .controller_down;
            }
        };

        sendPacket(init.io, &socket, server_address, message) catch |err| switch (err) {
            SendPacketError.LostConnection => {},
            SendPacketError.UnexpectedError => {
                @panic("An unexpected error occured while sending a packet\n");
            },
        };

        // clear everything below
        std.debug.print("\x1B[0J", .{});

        // go back up
        std.debug.print("\x1B[{d}F", .{lines_printed});
    }
}

const SendPacketError = error{ LostConnection, UnexpectedError };
fn sendPacket(io: Io, socket: *net.Socket, server: net.IpAddress, message: config.shared.ClientMessageUnion) SendPacketError!void {
    var write_buf: [1024]u8 = @splat(0);
    var len: usize = 0;

    switch (message) {
        .data => |data| {
            write_buf[0] = std.mem.nativeToBig(u8, @intFromEnum(config.shared.ClientMessageType.data));
            const backing_int = @typeInfo(@TypeOf(data)).@"struct".backing_integer.?;
            const big_rep = std.mem.nativeToBig(backing_int, @as(backing_int, @bitCast(data)));
            std.mem.bytesAsValue(backing_int, write_buf[1..]).* = big_rep;
            len = @sizeOf(config.shared.ClientMessageType) + @sizeOf(backing_int);
        },
        .controller_down => {
            write_buf[0] = std.mem.nativeToBig(u8, @intFromEnum(config.shared.ClientMessageType.controller_down));
            len = @sizeOf(config.shared.ClientMessageType);
        },
    }

    socket.send(io, &server, write_buf[0..len]) catch {
        const errno: c_int = std.c._errno().*;
        if (errno == @intFromEnum(linux.E.CONNREFUSED)) {
            return SendPacketError.LostConnection;
        } else {
            return SendPacketError.UnexpectedError;
        }
    };
}

fn createSocket(io: Io, address: net.IpAddress) !net.Socket {
    const connection = try address.connect(io, .{ .protocol = .udp, .mode = .dgram });
    // Since UDP uses datagrams we only need a port
    // There seems to be no way to just make a socket without first making a Stream, atleast easily
    const socket = connection.socket;

    return socket;
}
