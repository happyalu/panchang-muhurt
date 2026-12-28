const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const swisseph_src = b.dependency("swisseph", .{});
    const swisseph_src_path = swisseph_src.path("");

    // Use swisseph library as a dependency for Ephemeris.
    const swisseph_module = b.createModule(.{
        .optimize = optimize,
        .target = target,
        .link_libc = true,
    });
    swisseph_module.addCSourceFiles(.{
        .root = swisseph_src_path,
        .files = &swisseph_files,
    });

    swisseph_module.addIncludePath(swisseph_src_path);

    const swisseph_lib = b.addLibrary(.{
        .name = "swisseph",
        .linkage = .static,
        .version = .{ .major = 0, .minor = 1, .patch = 0 },
        .root_module = swisseph_module,
    });

    // Zig bindings for the C header, imported as "swisseph_c".
    const swisseph_c = b.addTranslateC(.{
        .root_source_file = swisseph_src.path("swephexp.h"),
        .target = target,
        .optimize = optimize,
    });
    swisseph_c.addIncludePath(swisseph_src_path);
    const swisseph_c_module = swisseph_c.createModule();
    swisseph_c_module.linkLibrary(swisseph_lib);

    const zig_webui_enableTLS = false;
    const zig_webui_isStatic = true;

    // Use zig-webui as a dependency for the UI.
    const zig_webui = b.dependency("zig_webui", .{
        .target = target,
        .optimize = optimize,
        .enable_tls = zig_webui_enableTLS,
        .is_static = zig_webui_isStatic,
    });

    // Build executable.
    const exe = b.addExecutable(.{
        .name = "panchang-muhurt",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
        .linkage = if (target.result.abi == .musl) .static else .dynamic,
    });

    // Don't show the console window when running on Windows.
    if (target.result.os.tag == .windows) {
        exe.subsystem = .windows;
    }

    exe.root_module.addImport("webui", zig_webui.module("webui"));
    exe.root_module.addImport("swisseph_c", swisseph_c_module);
    b.installArtifact(exe);

    if (target.result.os.tag == .macos) {
        const maybe_macos_sdk = b.lazyDependency("macos_sdk", .{});
        if (maybe_macos_sdk) |macos_sdk| {
            const macos_sdk_path = macos_sdk.path("");

            const webui_c_lib = zig_webui.builder.dependency("webui", .{
                .target = target,
                .optimize = optimize,
                .dynamic = !zig_webui_isStatic,
                .@"enable-tls" = zig_webui_enableTLS,
                .@"enable-webui-log" = zig_webui_enableTLS,
                .verbose = .err,
            }).artifact("webui");
            webui_c_lib.root_module.addSystemFrameworkPath(macos_sdk_path.path(b, "System/Library/Frameworks"));
            webui_c_lib.root_module.addSystemIncludePath(macos_sdk_path.path(b, "usr/include"));
            webui_c_lib.root_module.addLibraryPath(macos_sdk_path.path(b, "usr/lib"));

            exe.root_module.addSystemFrameworkPath(macos_sdk_path.path(b, "System/Library/Frameworks"));
            exe.root_module.addSystemIncludePath(macos_sdk_path.path(b, "usr/include"));
            exe.root_module.addLibraryPath(macos_sdk_path.path(b, "usr/lib"));
        }
    }

    addWebStep(b, swisseph_src);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());

    run_cmd.addPassthruArgs();

    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);

    const exe_unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/tests.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    exe_unit_tests.root_module.addImport("swisseph_c", swisseph_c_module);
    exe_unit_tests.root_module.addImport("webui", zig_webui.module("webui"));

    const run_exe_unit_tests = b.addRunArtifact(exe_unit_tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_exe_unit_tests.step);

    const zlinter = @import("zlinter");
    const lint_cmd = b.step("lint", "lint source code");
    lint_cmd.dependOn(step: {
        var builder = zlinter.builder(b, .{});
        builder.addRule(.{ .builtin = .declaration_naming }, .{});
        builder.addRule(.{ .builtin = .field_naming }, .{});
        builder.addRule(.{ .builtin = .file_naming }, .{});
        builder.addRule(.{ .builtin = .function_naming }, .{});
        builder.addRule(.{ .builtin = .max_positional_args }, .{});
        builder.addRule(.{ .builtin = .no_comment_out_code }, .{});
        builder.addRule(.{ .builtin = .no_deprecated }, .{});
        builder.addRule(.{ .builtin = .no_hidden_allocations }, .{});
        builder.addRule(.{ .builtin = .no_literal_args }, .{});
        builder.addRule(.{ .builtin = .no_orelse_unreachable }, .{});
        builder.addRule(.{ .builtin = .no_panic }, .{});
        builder.addRule(.{ .builtin = .no_swallow_error }, .{});
        builder.addRule(.{ .builtin = .no_unused }, .{});
        builder.addRule(.{ .builtin = .switch_case_ordering }, .{});
        break :step builder.build();
    });
}

const swisseph_files = [_][]const u8{ "swedate.c", "swehouse.c", "swejpl.c", "swemmoon.c", "swemplan.c", "sweph.c", "swephlib.c", "swecl.c", "swehel.c" };

// Builds the browser version into zig-out/web. Serve that folder over HTTP.
fn addWebStep(b: *std.Build, swisseph_src: *std.Build.Dependency) void {
    const target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .wasi });

    const swisseph_c = b.addTranslateC(.{
        .root_source_file = swisseph_src.path("swephexp.h"),
        .target = target,
        .optimize = .fast,
    });
    swisseph_c.addIncludePath(swisseph_src.path(""));

    const module = b.createModule(.{
        .root_source_file = b.path("src/wasm.zig"),
        .target = target,
        .optimize = .fast,
        .link_libc = true,
        .strip = true,
    });
    module.addImport("swisseph_c", swisseph_c.createModule());
    module.addIncludePath(swisseph_src.path(""));
    module.addCSourceFiles(.{
        .root = swisseph_src.path(""),
        .files = &swisseph_files,
        // Leave out swe_get_library_path, which needs dladdr.
        .flags = &.{"-DNO_SWE_GLP"},
    });

    const engine = b.addExecutable(.{ .name = "engine", .root_module = module });
    engine.entry = .disabled;
    engine.rdynamic = true;
    engine.wasi_exec_model = .reactor;

    const web_step = b.step("web", "Build the browser version into zig-out/web");
    const files = [_]struct { std.Build.LazyPath, []const u8 }{
        .{ engine.getEmittedBin(), "web/engine.wasm" },
        .{ b.path("src/ui/index.html"), "web/index.html" },
        .{ b.path("src/ui/style.css"), "web/style.css" },
        .{ b.path("src/ui/app.js"), "web/app.js" },
        .{ b.path("src/ui/vendor/vue.js"), "web/vue.js" },
        .{ b.path("src/ui/vendor/vue-LICENSE.txt"), "web/vue-LICENSE.txt" },
        .{ b.path("src/ui/vendor/tz-lookup.js"), "web/tz-lookup.js" },
        // The page loads webui.js; here it is replaced by the WebAssembly bridge.
        .{ b.path("src/web/webui.js"), "web/webui.js" },
        .{ b.path("src/web/worker.js"), "web/worker.js" },
        // Installing and offline use. worker.js downloads the ephemeris files.
        .{ b.path("src/web/sw.js"), "web/sw.js" },
        .{ b.path("src/web/manifest.webmanifest"), "web/manifest.webmanifest" },
        .{ b.path("src/web/icon-192.png"), "web/icon-192.png" },
        .{ b.path("src/web/icon-512.png"), "web/icon-512.png" },
    };
    for (files) |file| {
        web_step.dependOn(&b.addInstallFile(file[0], file[1]).step);
    }
}
