const std = @import("std");
const sdl3 = @import("sdl3");
const Io = std.Io;
const fps = 700;
const screen_width = 640;
const screen_height = 320;
const pixel_size = 10;
const font = [_]u8{
    0xF0, 0x90, 0x90, 0x90, 0xF0, // 0
    0x20, 0x60, 0x20, 0x20, 0x70, // 1
    0xF0, 0x10, 0xF0, 0x80, 0xF0, // 2
    0xF0, 0x10, 0xF0, 0x10, 0xF0, // 3
    0x90, 0x90, 0xF0, 0x10, 0x10, // 4
    0xF0, 0x80, 0xF0, 0x10, 0xF0, // 5
    0xF0, 0x80, 0xF0, 0x90, 0xF0, // 6
    0xF0, 0x10, 0x20, 0x40, 0x40, // 7
    0xF0, 0x90, 0xF0, 0x90, 0xF0, // 8
    0xF0, 0x90, 0xF0, 0x10, 0xF0, // 9
    0xF0, 0x90, 0xF0, 0x90, 0x90, // A
    0xE0, 0x90, 0xE0, 0x90, 0xE0, // B
    0xF0, 0x80, 0x80, 0x80, 0xF0, // C
    0xE0, 0x90, 0x90, 0x90, 0xE0, // D
    0xF0, 0x80, 0xF0, 0x80, 0xF0, // E
    0xF0, 0x80, 0xF0, 0x80, 0x80, // F
};
const rom = @embedFile("Pong (1 player).ch8");
pub fn main(init: std.process.Init) !void {
    defer sdl3.shutdown();
    const init_flags = sdl3.InitFlags{ .video = true };
    try sdl3.init(init_flags);
    defer sdl3.quit(init_flags);

    // Initial window setup.
    const window, const renderer = try sdl3.render.Renderer.initWithWindow("Hello SDL3", screen_width, screen_height, .{});
    defer window.deinit();
    defer renderer.deinit();

    // Useful for limiting the FPS and getting the delta time.
    var fps_capper = sdl3.extras.FramerateCapper(f32){ .mode = .{ .limited = fps } };
    // Prints to stderr, unbuffered, ignoring potential errors.
    var memory: [4096]u8 = [_]u8{0} ** 4096;
    @memcpy(memory[0x050..(0x050 + font.len)], font[0..]);
    @memcpy(memory[0x200..(0x200 + rom.len)], rom);

    var stack = std.ArrayList(u16).empty;
    defer stack.deinit(init.gpa);

    var rng = std.Random.DefaultPrng.init(42);
    const random = rng.random();

    var screen: [32][64]bool = [_][64]bool{[_]bool{false} ** 64} ** 32;
    var delay_timer: u8 = 0;
    var sound_timer: u8 = 0;

    var PC: u16 = 0x200;
    var I: u16 = 0;
    var V = [_]u8{0} ** 16;
    var quit = false;
    var timer_acc: f32 = 0.0;
    var render_acc: f32 = 0;
    var keys = [_]bool{false} ** 16;
    var keys_released = [_]bool{false} ** 16;
    while (!quit) {

        // Delay to limit the FPS, returned delta time not needed.
        const dt = fps_capper.delay();
        keys_released = [_]bool{false} ** 16;
        // Event logic.
        while (sdl3.events.poll()) |event| {
            switch (event) {
                .quit => quit = true,
                .terminating => quit = true,
                .key_down => |key| {
                    const scancode = key.scancode orelse unreachable;
                    if (scancode_to_hex(scancode)) |hex| {
                        keys[hex] = true;
                    }
                },
                .key_up => |key| {
                    const scancode = key.scancode orelse unreachable;
                    if (scancode_to_hex(scancode)) |hex| {
                        keys_released[hex] = true;
                        keys[hex] = false;
                    }
                },
                else => {},
            }
        }
        timer_acc += dt;
        render_acc += dt;
        while (timer_acc >= 1.0 / 60.0) {
            if (delay_timer > 0) {
                delay_timer -= 1;
            }
            if (sound_timer > 0) {
                sound_timer -= 1;
            }
            timer_acc -= 1.0 / 60.0;
        }
        const instruction_h: u16 = memory[PC];
        const instruction_l: u16 = memory[PC + 1];
        const instruction: u16 = (instruction_h << 8) | instruction_l;

        PC += 2;

        const opcode = (instruction >> 12) & 0xF;
        const X = (instruction >> 8) & 0xF;
        const Y = (instruction >> 4) & 0xF;
        const N = instruction & (0xF);
        const NN: u8 = @intCast(instruction & (0xFF));
        const NNN = instruction & (0xFFF);

        switch (opcode) {
            0 => {
                switch (NNN) {
                    0x0E0 => {
                        screen = [_][64]bool{[_]bool{false} ** 64} ** 32;
                    },
                    0x0EE => {
                        PC = stack.pop() orelse unreachable;
                    },
                    else => {
                        // TODO (operate on NNN)
                    },
                }
            },
            1 => {
                PC = NNN;
            },
            2 => {
                try stack.append(init.gpa, PC);
                PC = NNN;
            },
            3 => {
                if (V[X] == NN) {
                    PC += 2;
                }
            },
            4 => {
                if (V[X] != NN) {
                    PC += 2;
                }
            },
            5 => {
                if (V[X] == V[Y]) {
                    PC += 2;
                }
            },
            6 => {
                V[X] = NN;
            },
            7 => {
                V[X], _ = @addWithOverflow(V[X], NN);
            },
            8 => {
                switch (N) {
                    0 => {
                        V[X] = V[Y];
                    },
                    1 => {
                        V[X] |= V[Y];
                    },
                    2 => {
                        V[X] &= V[Y];
                    },
                    3 => {
                        V[X] ^= V[Y];
                    },
                    4 => {
                        V[X], const overflow = @addWithOverflow(V[X], V[Y]);
                        V[0xF] = overflow;
                    },
                    5 => {
                        V[X], const overflow = @subWithOverflow(V[X], V[Y]);
                        V[0xF] = ~overflow;
                    },
                    6 => {
                        const old_vx = V[X];
                        V[X] >>= 1;
                        V[0xF] = old_vx & 1;
                    },
                    7 => {
                        V[X], const overflow = @subWithOverflow(V[Y], V[X]);

                        V[0xF] = ~overflow;
                    },

                    0xE => {
                        const old_vx = V[X];
                        V[X] <<= 1;
                        V[0xF] = (old_vx >> 7) & 1;
                    },
                    else => unreachable,
                }
            },
            9 => {
                if (V[X] != V[Y]) {
                    PC += 2;
                }
            },
            0xA => {
                I = NNN;
            },
            0xB => {
                PC = NNN + V[0];
            },
            0xC => {
                V[X] = std.Random.int(random, u8) & NN;
            },
            0xD => {
                var x_coord = V[X];
                var y_coord = V[Y];
                x_coord = x_coord % 64;
                y_coord = y_coord % 32;
                V[0xF] = 0;
                for (0..N) |n| {
                    const sprite = memory[I + n];
                    var working_x_coord = x_coord;
                    for (0..8) |i| {
                        const bit: u1 = @intCast((sprite >> @intCast(7 - i)) & 0b1);
                        if (working_x_coord > 63) {
                            break;
                        }
                        if (bit == 1 and screen[y_coord][working_x_coord]) {
                            screen[y_coord][working_x_coord] = false;
                            V[0xF] = 1;
                        } else if (bit == 1 and !screen[y_coord][working_x_coord]) {
                            screen[y_coord][working_x_coord] = true;
                        }
                        working_x_coord += 1;
                    }
                    y_coord += 1;
                    if (y_coord > 31) {
                        break;
                    }
                }
            },
            0xE => {
                switch (NN) {
                    0x9E => {
                        if (keys[V[X] & 0xF]) {
                            PC += 2;
                        }
                    },
                    0xA1 => {
                        if (!keys[V[X] & 0xF]) {
                            PC += 2;
                        }
                    },
                    else => unreachable,
                }
            },
            0xF => {
                switch (NN) {
                    0x07 => {
                        V[X] = delay_timer;
                    },
                    0x15 => {
                        delay_timer = V[X];
                    },
                    0x18 => {
                        sound_timer = V[X];
                    },
                    0x1E => {
                        I += V[X];
                        if (I >= 0x1000) {
                            V[0xF] = 1;
                        }
                    },
                    0x0A => {
                        PC -= 2;
                        for (0..16) |hex_key| {
                            if (keys_released[hex_key]) {
                                PC += 2;
                                V[X] = @intCast(hex_key);
                                break;
                            }
                        }
                    },
                    0x29 => {
                        const letter = V[X] & 0xF;
                        I = 0x050 + letter * 5;
                    },
                    0x33 => {
                        const ones = V[X] % 10;
                        const tens = (V[X] / 10) % 10;
                        const hundreds = (V[X] / 100) % 10;
                        memory[I] = hundreds;
                        memory[I + 1] = tens;
                        memory[I + 2] = ones;
                    },
                    0x55 => {
                        for (0..(X + 1)) |x| {
                            memory[I + x] = V[x];
                        }
                    },
                    0x65 => {
                        for (0..(X + 1)) |x| {
                            V[x] = memory[I + x];
                        }
                    },
                    else => unreachable,
                }
            },
            else => unreachable,
        }

        if (render_acc >= 1.0 / 60.0) {

            // Update logic.
            try renderer.setDrawColor(.{ .r = 0, .g = 0, .b = 0, .a = 255 });
            try renderer.clear();
            try renderer.setDrawColor(.{ .r = 255, .g = 255, .b = 255, .a = 255 });

            var rect = sdl3.rect.FRect{
                .h = pixel_size,
                .w = pixel_size,
                .x = 0,
                .y = 0,
            };
            for (screen, 0..) |row, y_coord| {
                for (row, 0..) |pixel, x_coord| {
                    if (pixel) {
                        rect.x =
                            @floatFromInt(x_coord * pixel_size);
                        rect.y =
                            @floatFromInt(y_coord * pixel_size);
                        try renderer.renderFillRect(rect);
                    }
                }
            }

            try renderer.present();
            render_acc = 0;
        }
    }
}

fn hex_to_scancode(hex: u8) sdl3.Scancode {
    return switch (hex) {
        1 => .one,
        2 => .two,
        3 => .three,
        0xC => .four,
        4 => .q,
        5 => .w,
        6 => .e,
        0xD => .r,
        7 => .a,
        8 => .s,
        9 => .d,
        0xE => .f,
        0xA => .z,
        0 => .x,
        0xB => .c,
        0xF => .v,
        else => unreachable,
    };
}

fn scancode_to_hex(scancode: sdl3.Scancode) ?u8 {
    return switch (scancode) {
        .one => 1,
        .two => 2,
        .three => 3,
        .four => 0xC,
        .q => 4,
        .w => 5,
        .e => 6,
        .r => 0xD,
        .a => 7,
        .s => 8,
        .d => 9,
        .f => 0xE,
        .z => 0xA,
        .x => 0,
        .c => 0xB,
        .v => 0xF,
        else => null,
    };
}
