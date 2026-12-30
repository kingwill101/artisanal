/// Unified terminal module for artisanal.
///
/// This module provides a single source of truth for terminal operations
/// used throughout the package, including both static components and the
/// TUI runtime.
library;

// ANSI escape sequences
export 'ansi.dart' show Ansi;

// OSC 7501 Program Status Protocol
export 'program_status.dart'
    show
        ProgramStatus,
        ProgramStatusKind,
        ProgramStatusLimits,
        ProgramStatusRecord,
        ProgramStatusState,
        ProgramStatusStore,
        ProgramStatusSupport,
        ProgramStatusTerminalExtension;
export 'program_status_presentation.dart'
    show ProgramStatusPresentation, ProgramStatusStorePresentation;

// Terminal graphics protocol encoders are owned by Ultraviolet.
export 'package:ultraviolet/rendering.dart'
    show KittyImage, ITerm2Image, SixelImage;

// Key types and constants
export 'keys.dart' show Key, KeyType, Keys;

// Terminal interface and implementations (always available — io-free)
export 'terminal_base.dart'
    show Terminal, SplitTerminal, StringTerminal, RawModeGuard;

// Io-dependent terminal implementations (native only)
export 'terminal_io_impl.dart' if (dart.library.js_interop) 'terminal_io_stub.dart';

// Report probe (probe function is io-dependent, snapshot type is io-free)
export 'report_probe.dart' if (dart.library.js_interop) 'report_probe_stub.dart';

// Backend interface and io-free implementations
export 'backend.dart'
    show
        TerminalDimensions,
        TerminalBackend,
        BackendTerminal,
        EmbeddedTerminalBackend,
        TerminalBridge;

// Io-dependent backends (native only)
export 'backend_io_impl.dart' if (dart.library.js_interop) 'backend_io_stub.dart';

// Io-dependent bridge protocol, hosts, and stdin stream (native only)
export 'bridge_protocol.dart'
    if (dart.library.js_interop) 'bridge_protocol_stub.dart';
export 'browser_host.dart' if (dart.library.js_interop) 'browser_host_stub.dart';
export 'socket_host.dart' if (dart.library.js_interop) 'socket_host_stub.dart';
export 'stdin_stream.dart' if (dart.library.js_interop) 'stdin_stream_stub.dart';
