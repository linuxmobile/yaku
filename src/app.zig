//! All mutable app state lives here. The view only reads it; HTTP replies and
//! timers update it on the main thread and let nanoui redraw the next frame.
const std = @import("std");
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const config = @import("config.zig");
const keyring = @import("keyring.zig");
const languages = @import("languages.zig");
const theme = @import("theme.zig");
const providers = @import("providers.zig");
const paste = @import("paste.zig");
const view_mod = @import("view.zig");

const allocator = std.heap.c_allocator;

pub const Phase = enum { ready, translating, done, failed };

pub const AppState = struct {
    io: std.Io,
    env: *const std.process.Environ.Map,
    cfg: config.Config,
    themes: theme.Catalog,
    current_theme: ?ui.Theme = null,

    source: ui.TextBuffer = .{},
    key_buffer: ui.TextBuffer = .{},
    /// Owned result, replaced on every successful translation.
    result: ?[]u8 = null,
    phase: Phase = .ready,
    detail: [128]u8 = undefined,
    detail_len: usize = 0,

    source_index: ?usize = 1,
    target_index: ?usize = 2,
    provider_index: ?usize = 0,
    theme_index: ?usize = 0,
    settings_open: bool = false,
    source_lang_open: bool = false,
    target_lang_open: bool = false,

    /// Bumped on every edit; timers and replies carry the seq they belong to.
    pending_seq: u64 = 0,

    pub fn init(process_init: std.process.Init) AppState {
        const io = process_init.io;
        var cfg = config.Config.load(io, allocator);
        var key_warning = false;
        if (config.legacyApiKey(io, allocator)) |old| {
            defer allocator.free(old);
            const stored = keyring.store(allocator, old);
            cfg.set(allocator, .api_key, old) catch {};
            if (stored) {
                cfg.save(io, allocator) catch {};
            } else {
                key_warning = true;
            }
        } else if (keyring.load(allocator)) |key| {
            defer allocator.free(key);
            cfg.set(allocator, .api_key, key) catch {};
        }
        const themes = theme.Catalog.init(io, allocator);
        var s = AppState{
            .io = io,
            .env = process_init.environ_map,
            .cfg = cfg,
            .themes = themes,
        };
        s.syncFromConfig();
        _ = s.key_buffer.replace(0, 0, cfg.api_key);
        if (key_warning) s.setStatus(.failed, "Could not move the API key to the keyring");
        s.source.focus();
        return s;
    }

    pub fn deinit(self: *AppState) void {
        self.source.deinit();
        self.key_buffer.deinit();
        if (self.result) |r| allocator.free(r);
        self.result = null;
        self.cfg.deinit(allocator);
        self.themes.deinit(allocator);
    }

    pub fn view(self: *AppState, c: *ui.Context) void {
        c.theme_chosen = self.current_theme;
        if (c.shortcut(.{ .key = ',', .cmd = true })) self.settings_open = true;
        const was_open = self.settings_open;
        view_mod.draw(self, c);
        // The sheet's close button writes `settings_open` while it is drawn.
        if (was_open and !self.settings_open) {
            self.saveSettings();
            self.persistKey();
        }
    }

    pub fn statusText(self: *const AppState) []const u8 {
        return switch (self.phase) {
            .ready => "Type to translate",
            .translating => "Translating…",
            .done => "Translated · Enter to paste",
            .failed => self.detail[0..self.detail_len],
        };
    }

    pub fn setStatus(self: *AppState, phase: Phase, detail: []const u8) void {
        self.phase = phase;
        self.detail_len = @min(detail.len, self.detail.len);
        @memcpy(self.detail[0..self.detail_len], detail[0..self.detail_len]);
    }

    pub fn textChanged(self: *AppState) void {
        self.pending_seq += 1;
        if (std.mem.trim(u8, self.source.text(), " \t\r\n").len == 0) {
            self.clearResult();
            self.setStatus(.ready, "");
            return;
        }
        self.setStatus(.translating, "");
        const timer = allocator.create(Timer) catch return;
        timer.* = .{ .state = self, .seq = self.pending_seq };
        nanoui.App.after(self.cfg.debounce_ms, timer, timerFired);
    }

    pub fn pasteResult(self: *AppState) void {
        const text = self.result orelse {
            self.setStatus(.failed, "Nothing to paste yet");
            return;
        };
        if (paste.copyAndPaste(text, self.io, self.env)) {
            self.setStatus(.done, "Pasted into the previous app");
        } else {
            self.setStatus(.done, "Copied · press Ctrl+V to paste");
        }
    }

    pub fn copyResult(self: *AppState) void {
        const text = self.result orelse {
            self.setStatus(.failed, "Nothing to copy yet");
            return;
        };
        paste.copy(text);
        self.setStatus(.done, "Copied to clipboard");
    }

    pub fn clearSource(self: *AppState) void {
        self.source.remove(0, self.source.text().len);
        self.source.want_caret = 0;
        self.source.focus();
        self.clearResult();
        self.setStatus(.ready, "");
    }

    pub fn clearResult(self: *AppState) void {
        if (self.result) |r| allocator.free(r);
        self.result = null;
    }

    pub fn setLanguage(self: *AppState, which: LanguageSlot, index: usize) void {
        const deepl = self.cfg.provider != .google;
        const code = languages.codeAt(index, deepl);
        switch (which) {
            .source => {
                self.source_index = index;
                self.cfg.set(allocator, .source, code) catch return;
            },
            .target => {
                self.target_index = index;
                self.cfg.set(allocator, .target, code) catch return;
            },
        }
        self.textChanged();
    }

    pub fn swapLanguages(self: *AppState) void {
        const source = self.source_index orelse 0;
        const target = self.target_index orelse 1;
        self.setLanguage(.source, target);
        self.setLanguage(.target, source);
        self.saveSettings();
    }

    pub fn setApiKey(self: *AppState, key: []const u8) void {
        if (std.mem.eql(u8, self.cfg.api_key, key)) return;
        self.cfg.set(allocator, .api_key, key) catch {};
    }

    fn persistKey(self: *AppState) void {
        if (!keyring.store(allocator, self.cfg.api_key)) {
            self.setStatus(.failed, "Keyring unavailable — key not saved");
        }
    }

    pub fn setProvider(self: *AppState, p: config.Provider) void {
        if (self.cfg.provider == p) return;
        self.cfg.provider = p;
        self.provider_index = config.providerIndex(p);
        self.syncLanguages();
        self.textChanged();
    }

    /// The top chip steps through providers; full options stay in Settings.
    pub fn cycleProvider(self: *AppState) void {
        const next = (config.providerIndex(self.cfg.provider) + 1) % config.provider_count;
        self.setProvider(config.providerAt(next));
        self.saveSettings();
    }

    pub fn setTheme(self: *AppState, name: []const u8) void {
        if (std.mem.eql(u8, self.cfg.theme, name)) return;
        self.cfg.set(allocator, .theme, name) catch return;
        self.current_theme = theme.resolve(name, self.io, allocator);
        self.theme_index = self.themes.indexOf(name);
    }

    pub fn saveSettings(self: *AppState) void {
        self.cfg.save(self.io, allocator) catch self.setStatus(.failed, "Could not save settings");
    }

    pub fn syncFromConfig(self: *AppState) void {
        self.provider_index = config.providerIndex(self.cfg.provider);
        self.theme_index = self.themes.indexOf(self.cfg.theme);
        self.current_theme = theme.resolve(self.cfg.theme, self.io, allocator);
        self.syncLanguages();
    }

    fn syncLanguages(self: *AppState) void {
        const deepl = self.cfg.provider != .google;
        self.source_index = languages.indexOfCode(self.cfg.source, deepl);
        const target = if (std.mem.eql(u8, self.cfg.target, "auto")) "EN" else self.cfg.target;
        self.target_index = languages.indexOfCode(target, deepl);
    }

    fn send(self: *AppState, seq: u64) void {
        if (self.cfg.provider != .google and self.cfg.api_key.len == 0) {
            self.setStatus(.failed, "Add a DeepL API key in Settings");
            return;
        }
        const pending = allocator.create(Pending) catch return;
        pending.* = .{ .state = self, .seq = seq };
        const deepl = self.cfg.provider != .google;
        var target = languages.codeAt(self.target_index orelse 2, deepl);
        if (target.len == 0 or std.ascii.eqlIgnoreCase(target, "auto")) {
            target = if (deepl) "EN" else "en";
        }
        providers.translate(allocator, .{
            .provider = self.cfg.provider,
            .api_key = self.cfg.api_key,
            .text = self.source.text(),
            .source = languages.codeAt(self.source_index orelse 0, deepl),
            .target = target,
        }, pending, Pending.onProviderOutcome);
    }

    /// Called by the HTTP callback for both providers. `seq` identifies the
    /// text that was sent, so an older reply can never overwrite a newer one.
    pub fn onProviderOutcome(self: *AppState, seq: u64, outcome: providers.Outcome) void {
        if (seq != self.pending_seq) return;
        switch (outcome) {
            .ok => |text| {
                const copy = allocator.dupe(u8, text) catch {
                    self.setStatus(.failed, "Out of memory");
                    return;
                };
                self.clearResult();
                self.result = copy;
                self.setStatus(.done, "");
            },
            .err => |message| self.setStatus(.failed, message),
        }
    }
};

pub const LanguageSlot = enum { source, target };

const Timer = struct {
    state: *AppState,
    seq: u64,
};

fn timerFired(raw: ?*anyopaque) callconv(.c) void {
    const timer: *Timer = @ptrCast(@alignCast(raw orelse return));
    const state = timer.state;
    const seq = timer.seq;
    allocator.destroy(timer);
    if (seq == state.pending_seq) state.send(seq);
}

const Pending = struct {
    state: *AppState,
    seq: u64,

    pub fn onProviderOutcome(p: *Pending, outcome: providers.Outcome) void {
        const state = p.state;
        const seq = p.seq;
        allocator.destroy(p);
        state.onProviderOutcome(seq, outcome);
    }
};
