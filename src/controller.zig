const std = @import("std");
const linux = std.os.linux;
const Io = std.Io;
const config = @import("config.zig");
const c = @import("c");

pub const Controller = struct {
    info: ControllerInfo,
    file: Io.File,
    data: config.shared.ControllerData,
    name: [1024:0]u8,

    const ControllerInfo = struct {
        x_abs_min: i32,
        x_abs_max: i32,
        y_abs_min: i32,
        y_abs_max: i32,
        x_r_abs_min: i32,
        x_r_abs_max: i32,
        y_r_abs_min: i32,
        y_r_abs_max: i32,
    };

    fn normalizeAndClamp(input: i32, min: i32, max: i32) f32 {
        const norm = 2 * (@as(f32, @floatFromInt(input - min)) / @as(f32, @floatFromInt(max - min))) - 1;
        // paranoid operation
        return std.math.clamp(norm, -1.0, 1.0);
    }

    pub const ConfiguringControllerError = error{ UnableToGetConfig, FileOperationFailure };
    pub fn findController(io: Io) ConfiguringControllerError!?@This() {
        var name: [1024:0]u8 = @splat(0);
        const con_file = find_controller: {
            const inputs_path: []const u8 = "/dev/input/by-id/";
            var inputs_dir = Io.Dir.openDirAbsolute(io, inputs_path, .{ .iterate = true }) catch return error.FileOperationFailure;
            defer inputs_dir.close(io);
            var iter = inputs_dir.iterate();
            while (iter.next(io) catch return error.FileOperationFailure) |file| {
                if (std.mem.find(u8, file.name, "event-joystick")) |_| {
                    @memcpy(name[0..inputs_path.len], inputs_path);
                    @memcpy(name[inputs_path.len .. inputs_path.len + file.name.len], file.name);

                    break :find_controller inputs_dir.openFile(io, file.name, .{}) catch return error.FileOperationFailure;
                }
            }
            return null;
        };

        const controller_info: ControllerInfo = get_config: {
            var axis_info: c.input_absinfo = undefined;
            var con_info: ControllerInfo = undefined;
            if (linux.errno(linux.ioctl(con_file.handle, @intCast(c.EVIOCGABS(c.ABS_X)), @intFromPtr(&axis_info))) != .SUCCESS) {
                std.debug.panic("Failed to get info on ABS\n", .{});
            }
            con_info.x_abs_min = axis_info.minimum;
            con_info.x_abs_max = axis_info.maximum;

            if (linux.errno(linux.ioctl(con_file.handle, @intCast(c.EVIOCGABS(c.ABS_Y)), @intFromPtr(&axis_info))) != .SUCCESS) {
                std.debug.panic("Failed to get info on ABS\n", .{});
            }
            con_info.y_abs_min = axis_info.minimum;
            con_info.y_abs_max = axis_info.maximum;

            if (linux.errno(linux.ioctl(con_file.handle, @intCast(c.EVIOCGABS(c.ABS_RX)), @intFromPtr(&axis_info))) != .SUCCESS) {
                std.debug.panic("Failed to get info on ABS\n", .{});
            }
            con_info.x_r_abs_min = axis_info.minimum;
            con_info.x_r_abs_max = axis_info.maximum;

            if (linux.errno(linux.ioctl(con_file.handle, @intCast(c.EVIOCGABS(c.ABS_RY)), @intFromPtr(&axis_info))) != .SUCCESS) {
                std.debug.panic("Failed to get info on ABS\n", .{});
            }
            con_info.y_r_abs_min = axis_info.minimum;
            con_info.y_r_abs_max = axis_info.maximum;

            break :get_config con_info;
        };

        return .{ .file = con_file, .name = name, .info = controller_info, .data = .{} };
    }

    pub fn close(self: @This(), io: Io) void {
        self.file.close(io);
    }

    const ControllerError = error{ ControllerDisconected, UnexpectedReadingError };
    pub fn readFromController(self: *@This(), io: Io) ControllerError!void {
        var controller_buf: [1024]u8 = @splat(0);
        var controller_reader = self.file.readerStreaming(io, &controller_buf);

        while (true) {
            const event_or_err = controller_reader.interface.takeStruct(c.input_event, .native);

            if (event_or_err) |event| {
                switch (event.type) {
                    c.EV_KEY => {
                        switch (event.code) {
                            c.BTN_SOUTH => self.data.buttons.south = event.value == 1,
                            c.BTN_EAST => self.data.buttons.east = event.value == 1,
                            c.BTN_NORTH => self.data.buttons.north = event.value == 1,
                            c.BTN_WEST => self.data.buttons.west = event.value == 1,
                            c.BTN_TL => self.data.l1 = event.value == 1,
                            c.BTN_TR => self.data.r1 = event.value == 1,
                            c.BTN_TL2 => self.data.l2 = event.value == 1,
                            c.BTN_TR2 => self.data.r2 = event.value == 1,
                            c.BTN_THUMBL => self.data.l3 = event.value == 1,
                            c.BTN_THUMBR => self.data.r3 = event.value == 1,
                            c.BTN_DPAD_UP => self.data.d_pad.up = event.value == 1,
                            c.BTN_DPAD_RIGHT => self.data.d_pad.right = event.value == 1,
                            c.BTN_DPAD_DOWN => self.data.d_pad.down = event.value == 1,
                            c.BTN_DPAD_LEFT => self.data.d_pad.left = event.value == 1,
                            else => {},
                        }
                    },
                    c.EV_ABS => {
                        switch (event.code) {
                            c.ABS_HAT0X => {
                                if (event.value == -1) {
                                    self.data.d_pad.left = true;
                                    self.data.d_pad.right = false;
                                } else if (event.value == 1) {
                                    self.data.d_pad.left = false;
                                    self.data.d_pad.right = true;
                                } else {
                                    self.data.d_pad.left = false;
                                    self.data.d_pad.right = false;
                                }
                            },
                            c.ABS_HAT0Y => {
                                if (event.value == -1) {
                                    self.data.d_pad.up = true;
                                    self.data.d_pad.down = false;
                                } else if (event.value == 1) {
                                    self.data.d_pad.up = false;
                                    self.data.d_pad.down = true;
                                } else {
                                    self.data.d_pad.up = false;
                                    self.data.d_pad.down = false;
                                }
                            },
                            c.ABS_X => {
                                self.data.left_stick.x = normalizeAndClamp(event.value, self.info.x_abs_min, self.info.x_abs_max);
                            },
                            c.ABS_Y => {
                                self.data.left_stick.y = normalizeAndClamp(event.value, self.info.y_abs_min, self.info.y_abs_max);
                            },
                            c.ABS_RX => {
                                self.data.right_stick.x = normalizeAndClamp(event.value, self.info.x_r_abs_min, self.info.x_r_abs_max);
                            },
                            c.ABS_RY => {
                                self.data.right_stick.y = normalizeAndClamp(event.value, self.info.y_r_abs_min, self.info.y_r_abs_max);
                            },
                            else => {},
                        }
                    },
                    else => {},
                }
            } else |err| {
                switch (err) {
                    error.ReadFailed => {
                        switch (controller_reader.err.?) {
                            error.Canceled => return,
                            error.Unexpected => {
                                const errno: c_int = std.c._errno().*;
                                // This has to be done because the errno NODEV is not yet handled by zig when reading from a file
                                // NODEV is 19
                                if (errno == @intFromEnum(linux.E.NODEV)) {
                                    // std.debug.print("Controller Disconnected\n", .{});
                                    return ControllerError.ControllerDisconected;
                                } else {
                                    return ControllerError.UnexpectedReadingError;
                                }
                            },
                            else => {
                                return ControllerError.UnexpectedReadingError;
                            },
                        }
                        continue;
                    },
                    error.EndOfStream => {
                        std.debug.print("End of stream\n", .{});
                        continue;
                    },
                }
            }
        }
    }
};
