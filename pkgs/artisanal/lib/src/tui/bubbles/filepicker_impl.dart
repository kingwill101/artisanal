import 'dart:io';
import 'dart:math' as math;

import 'package:artisanal/style.dart';
import 'package:path/path.dart' as p;

import '../cmd.dart';
import '../component.dart';
import '../msg.dart';
import 'key_binding.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Messages
// ─────────────────────────────────────────────────────────────────────────────

/// Message sent when directory contents are read.
class FilePickerReadDirMsg extends Msg {
  const FilePickerReadDirMsg(this.id, this.entries);

  /// The ID of the file picker that requested this directory read.
  final int id;

  /// The directory entries read.
  final List<FileSystemEntity> entries;
}

/// Error message when reading a directory fails.
class FilePickerErrorMsg extends Msg {
  const FilePickerErrorMsg(this.id, this.error);

  /// The ID of the file picker that encountered the error.
  final int id;

  /// The error message.
  final String error;
}

// ─────────────────────────────────────────────────────────────────────────────
// Key Map
// ─────────────────────────────────────────────────────────────────────────────

/// Key mappings for the file picker component.
class FilePickerKeyMap {
  FilePickerKeyMap()
    : goToTop = KeyBinding.withHelp(['g', 'home'], 'g/home', 'go to start'),
      goToLast = KeyBinding.withHelp(['G', 'end'], 'G/end', 'go to end'),
      down = KeyBinding.withHelp(
        ['j', 'down', 'ctrl+n'],
        'j/${Arrows.down}',
        'down',
      ),
      up = KeyBinding.withHelp(['k', 'up', 'ctrl+p'], 'k/${Arrows.up}', 'up'),
      pageUp = KeyBinding.withHelp(
        ['K', 'pgup', 'ctrl+u'],
        'K/pgup',
        'page up',
      ),
      pageDown = KeyBinding.withHelp(
        ['J', 'pgdown', 'ctrl+d'],
        'J/pgdown',
        'page down',
      ),
      toggleHidden = KeyBinding.withHelp(['.'], '.', 'toggle hidden'),
      back = KeyBinding.withHelp(
        ['h', 'backspace', 'left', 'esc'],
        'h/${Arrows.left}',
        'go back',
      ),
      open = KeyBinding.withHelp(
        ['l', 'right', 'enter'],
        'l/${Arrows.right}/enter',
        'open',
      ),
      select = KeyBinding.withHelp(['enter'], 'enter', 'select');

  /// Move cursor to the first item.
  final KeyBinding goToTop;

  /// Move cursor to the last item.
  final KeyBinding goToLast;

  /// Move cursor down one item.
  final KeyBinding down;

  /// Move cursor up one item.
  final KeyBinding up;

  /// Move cursor up one page.
  final KeyBinding pageUp;

  /// Move cursor down one page.
  final KeyBinding pageDown;

  /// Go back to parent directory.
  final KeyBinding back;

  /// Toggle hidden file visibility.
  final KeyBinding toggleHidden;

  /// Open the selected directory.
  final KeyBinding open;

  /// Select the current file or directory.
  final KeyBinding select;

  /// Returns a list of all key bindings for use with help views.
  List<KeyBinding> get fullHelp => [
    goToTop,
    goToLast,
    down,
    up,
    pageUp,
    pageDown,
    toggleHidden,
    back,
    open,
    select,
  ];

  /// Returns a short list of key bindings for compact help views.
  List<KeyBinding> get shortHelp => [up, down, open, back];
}

// ─────────────────────────────────────────────────────────────────────────────
// Styles
// ─────────────────────────────────────────────────────────────────────────────

/// Styles for the file picker component.
class FilePickerStyles {
  FilePickerStyles({
    Style? cursor,
    Style? symlink,
    Style? directory,
    Style? file,
    Style? permission,
    Style? selected,
    Style? disabledCursor,
    Style? disabledFile,
    Style? disabledSelected,
    Style? fileSize,
    Style? emptyDirectory,
  }) : cursor = cursor ?? Style().foreground(AnsiColor(212)),
       symlink = symlink ?? Style().foreground(AnsiColor(36)),
       directory = directory ?? Style().foreground(AnsiColor(99)),
       file = file ?? Style(),
       permission = permission ?? Style().foreground(AnsiColor(244)),
       selected = selected ?? Style().bold().foreground(AnsiColor(212)),
       disabledCursor = disabledCursor ?? Style().foreground(AnsiColor(247)),
       disabledFile = disabledFile ?? Style().foreground(AnsiColor(243)),
       disabledSelected =
           disabledSelected ?? Style().foreground(AnsiColor(247)),
       // Width must cover the 8-cell padded size field, or the
       // style wraps the size onto its own line mid-row.
       fileSize = fileSize ?? Style().foreground(AnsiColor(240)).width(8),
       emptyDirectory =
           emptyDirectory ?? Style().foreground(AnsiColor(240)).italic();

  /// Style for the cursor character.
  final Style cursor;

  /// Style for symbolic links.
  final Style symlink;

  /// Style for directories.
  final Style directory;

  /// Style for regular files.
  final Style file;

  /// Style for file permissions.
  final Style permission;

  /// Style for the selected item.
  final Style selected;

  /// Style for disabled cursor (when selecting a disabled file).
  final Style disabledCursor;

  /// Style for disabled files.
  final Style disabledFile;

  /// Style for selected disabled files.
  final Style disabledSelected;

  /// Style for file sizes.
  final Style fileSize;

  /// Style for empty directory message.
  final Style emptyDirectory;
}

// ─────────────────────────────────────────────────────────────────────────────
// View State Stack
// ─────────────────────────────────────────────────────────────────────────────

/// Stores the view state when navigating into directories.
class ViewState {
  const ViewState(this.selected, this.min, this.max);

  final int selected;
  final int min;
  final int max;
}

// ─────────────────────────────────────────────────────────────────────────────
// File Entry
// ─────────────────────────────────────────────────────────────────────────────

/// A file entry with cached stat information.
class FileEntry {
  FileEntry({required this.entity, this.stat});

  /// The file system entity.
  final FileSystemEntity entity;

  /// Cached stat information (optional).
  final FileStat? stat;

  /// Returns the file name.
  String get name => p.basename(entity.path);

  /// Returns whether this is a directory.
  bool get isDirectory => entity is Directory;

  /// Returns whether this is a symbolic link.
  bool get isSymlink => stat != null && stat!.type == FileSystemEntityType.link;

  /// Returns the file size.
  int get size => stat?.size ?? 0;

  /// Returns the file mode/permissions.
  int get mode => stat?.mode ?? 0;

  /// Returns permissions as a string (e.g., "rwxr-xr-x").
  String get permissions {
    if (stat == null) return '---------';
    final m = stat!.mode;
    return _modeString(m);
  }

  static String _modeString(int mode) {
    final buf = StringBuffer();
    // Owner
    buf.write(mode & 0x100 != 0 ? 'r' : '-');
    buf.write(mode & 0x80 != 0 ? 'w' : '-');
    buf.write(mode & 0x40 != 0 ? 'x' : '-');
    // Group
    buf.write(mode & 0x20 != 0 ? 'r' : '-');
    buf.write(mode & 0x10 != 0 ? 'w' : '-');
    buf.write(mode & 0x8 != 0 ? 'x' : '-');
    // Other
    buf.write(mode & 0x4 != 0 ? 'r' : '-');
    buf.write(mode & 0x2 != 0 ? 'w' : '-');
    buf.write(mode & 0x1 != 0 ? 'x' : '-');
    return buf.toString();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Global ID Counter
// ─────────────────────────────────────────────────────────────────────────────

/// Global counter for unique file picker IDs.
///
/// This is safe in Dart's single-threaded execution model. Each file picker
/// gets a unique ID to identify its messages (e.g., [FilePickerReadDirDone]).
int _lastFilePickerId = 0;

int _nextFilePickerId() {
  return _lastFilePickerId++;
}

// ─────────────────────────────────────────────────────────────────────────────
// File Picker Model
// ─────────────────────────────────────────────────────────────────────────────

/// A file picker model for navigating and selecting files.
///
/// The file picker displays a list of files and directories and allows
/// the user to navigate through the file system and select files.
///
/// Example:
/// ```dart
/// final picker = FilePickerModel(
///   currentDirectory: Directory.current.path,
///   allowedTypes: ['.dart', '.yaml'],
/// );
/// final (model, cmd) = picker.init();
/// ```
class FilePickerModel extends ViewComponent {
  /// Creates a new file picker model.
  ///
  /// [_currentDirectory] is the starting directory.
  /// `allowedTypes` is a list of allowed file extensions (e.g., `['.dart', '.txt']`).
  /// [_fileAllowed] whether files can be selected.
  /// [_dirAllowed] whether directories can be selected.
  /// [_showHidden] whether to show hidden files.
  /// [_showPermissions] whether to show file permissions.
  /// [_showSize] whether to show file sizes.
  /// [height] is the visible height of the file list.
  FilePickerModel({
    required this._currentDirectory,
    List<String>? allowedTypes,
    this._fileAllowed = true,
    this._dirAllowed = false,
    this._showHidden = false,
    this._showPermissions = true,
    this._showSize = true,
    int height = 10,
    this._width = 0,
    this._autoHeight = true,
    this._cursor = '> ',
    FilePickerKeyMap? keyMap,
    FilePickerStyles? styles,
  }) : _allowedTypes = allowedTypes ?? [],
       _height = height,
       _keyMap = keyMap ?? FilePickerKeyMap(),
       _styles = styles ?? FilePickerStyles(),
       _files = [],
       _selected = 0,
       _min = 0,
       _max = height - 1,
       _selectedPath = null,
       _selectedStack = [],
       _id = _nextFilePickerId(),
       _errorMessage = null;

  /// Private constructor for copyWith.
  FilePickerModel._({
    required this._currentDirectory,
    required this._allowedTypes,
    required this._fileAllowed,
    required this._dirAllowed,
    required this._showHidden,
    required this._showPermissions,
    required this._showSize,
    required this._height,
    required this._autoHeight,
    required this._cursor,
    required this._keyMap,
    required this._styles,
    required this._files,
    required this._selected,
    required this._min,
    required this._max,
    required this._width,
    required this._selectedPath,
    required this._selectedStack,
    required this._id,
    this._errorMessage,
  });

  // ─────────────────────────────────────────────────────────────────────────────
  // Fields
  // ─────────────────────────────────────────────────────────────────────────────

  final String _currentDirectory;
  List<String> _allowedTypes;
  bool _fileAllowed;
  bool _dirAllowed;
  final bool _showHidden;
  final bool _showPermissions;
  final bool _showSize;
  int _height;
  final bool _autoHeight;
  final String _cursor;
  final FilePickerKeyMap _keyMap;
  final FilePickerStyles _styles;
  final List<FileEntry> _files;
  final int _selected;
  int _min;
  int _max;
  int _width;
  final String? _selectedPath;
  final List<ViewState> _selectedStack;
  final int _id;
  final String? _errorMessage;

  // ─────────────────────────────────────────────────────────────────────────────
  // Getters
  // ─────────────────────────────────────────────────────────────────────────────

  /// The current directory being displayed.
  String get currentDirectory => _currentDirectory;

  /// The list of allowed file extensions.
  List<String> get allowedTypes => _allowedTypes;

  /// Whether files can be selected.
  bool get fileAllowed => _fileAllowed;

  /// Whether directories can be selected.
  bool get dirAllowed => _dirAllowed;

  /// Whether hidden files are shown.
  bool get showHidden => _showHidden;

  /// Whether permissions are shown.
  bool get showPermissions => _showPermissions;

  /// Whether file sizes are shown.
  bool get showSize => _showSize;

  /// The visible height of the file list.
  int get height => _height;

  /// Whether the height is automatically adjusted.
  bool get autoHeight => _autoHeight;

  /// Row width budget in cells; 0 means unbounded.
  int get width => _width;

  /// The cursor string.
  String get cursor => _cursor;

  /// The key map.
  FilePickerKeyMap get keyMap => _keyMap;

  /// The styles.
  FilePickerStyles get styles => _styles;

  /// The files in the current directory.
  List<FileEntry> get files => _files;

  /// The currently selected index.
  int get selected => _selected;

  /// The selected file/directory path (null if nothing selected).
  String? get selectedPath => _selectedPath;

  /// Last error message (read failures, disabled selection, etc.).
  String? get errorMessage => _errorMessage;

  /// Internal ID for this file picker.
  int get id => _id;

  // ─────────────────────────────────────────────────────────────────────────────
  // Copy With
  // ─────────────────────────────────────────────────────────────────────────────

  /// Creates a copy of this model with the given fields replaced.
  FilePickerModel copyWith({
    String? currentDirectory,
    List<String>? allowedTypes,
    bool? fileAllowed,
    bool? dirAllowed,
    bool? showHidden,
    bool? showPermissions,
    bool? showSize,
    int? height,
    int? width,
    bool? autoHeight,
    String? cursor,
    FilePickerKeyMap? keyMap,
    FilePickerStyles? styles,
    List<FileEntry>? files,
    int? selected,
    int? min,
    int? max,
    String? selectedPath,
    bool clearSelectedPath = false,
    List<ViewState>? selectedStack,
    int? id,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FilePickerModel._(
      currentDirectory: currentDirectory ?? _currentDirectory,
      allowedTypes: allowedTypes ?? _allowedTypes,
      fileAllowed: fileAllowed ?? _fileAllowed,
      dirAllowed: dirAllowed ?? _dirAllowed,
      showHidden: showHidden ?? _showHidden,
      showPermissions: showPermissions ?? _showPermissions,
      showSize: showSize ?? _showSize,
      height: height ?? _height,
      width: width ?? _width,
      autoHeight: autoHeight ?? _autoHeight,
      cursor: cursor ?? _cursor,
      keyMap: keyMap ?? _keyMap,
      styles: styles ?? _styles,
      files: files ?? _files,
      selected: selected ?? _selected,
      min: min ?? _min,
      max: max ?? _max,
      selectedPath: clearSelectedPath ? null : (selectedPath ?? _selectedPath),
      selectedStack: selectedStack ?? _selectedStack,
      id: id ?? _id,
      errorMessage: clearError ? null : (errorMessage ?? _errorMessage),
    );
  }

  /// Sets the allowed file extensions.
  void setAllowedExtensions(List<String> extensions) {
    _allowedTypes = extensions;
  }

  /// Sets whether directories can be selected.
  void setDirAllowed(bool allowed) {
    _dirAllowed = allowed;
  }

  /// Sets whether files can be selected.
  void setFileAllowed(bool allowed) {
    _fileAllowed = allowed;
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // Init
  // ─────────────────────────────────────────────────────────────────────────────

  /// Initializes the file picker.
  ///
  /// Returns a command to read the initial directory.
  @override
  Cmd? init() {
    return _readDir(_currentDirectory, _showHidden);
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // Update
  // ─────────────────────────────────────────────────────────────────────────────

  @override
  (FilePickerModel, Cmd?) update(Msg msg) {
    switch (msg) {
      case FilePickerReadDirMsg():
        if (msg.id != _id) return (this, null);
        return _handleReadDir(msg);

      case FilePickerErrorMsg():
        if (msg.id != _id) return (this, null);
        return (copyWith(errorMessage: msg.error), null);

      case WindowSizeMsg():
        final newWidth = msg.width > 0 ? msg.width : _width;
        if (_autoHeight) {
          final newHeight = msg.height - 5; // marginBottom = 5
          return (
            copyWith(height: newHeight, width: newWidth, max: newHeight - 1),
            null,
          );
        }
        return (copyWith(width: newWidth, max: _height - 1), null);

      case KeyMsg():
        return _handleKeyMsg(msg);

      default:
        return (this, null);
    }
  }

  (FilePickerModel, Cmd?) _handleReadDir(FilePickerReadDirMsg msg) {
    final entries = msg.entries.map((e) {
      try {
        final stat = e.statSync();
        return FileEntry(entity: e, stat: stat);
      } catch (_) {
        // stat() may fail for inaccessible files; create entry without stat.
        return FileEntry(entity: e);
      }
    }).toList();

    // Sort: directories first, then by name
    entries.sort((a, b) {
      if (a.isDirectory && !b.isDirectory) return -1;
      if (!a.isDirectory && b.isDirectory) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return (
      copyWith(
        files: entries,
        max: math.max(_max, _height - 1),
        clearError: true,
      ),
      null,
    );
  }

  (FilePickerModel, Cmd?) _handleKeyMsg(KeyMsg msg) {
    final key = msg.key;

    // Down
    if (key.matchesSingle(_keyMap.down)) {
      return _moveDown();
    }

    // Up
    if (key.matchesSingle(_keyMap.up)) {
      return _moveUp();
    }

    // Go to top
    if (key.matchesSingle(_keyMap.goToTop)) {
      return _goToTop();
    }

    // Go to last
    if (key.matchesSingle(_keyMap.goToLast)) {
      return _goToLast();
    }

    // Page down
    if (key.matchesSingle(_keyMap.pageDown)) {
      return _pageDown();
    }

    // Page up
    if (key.matchesSingle(_keyMap.pageUp)) {
      return _pageUp();
    }

    // Toggle hidden
    if (key.matchesSingle(_keyMap.toggleHidden)) {
      final newShowHidden = !_showHidden;
      return (
        copyWith(showHidden: newShowHidden, clearError: true),
        _readDir(_currentDirectory, newShowHidden),
      );
    }

    // Back
    if (key.matchesSingle(_keyMap.back)) {
      return _goBack();
    }

    // Open (includes Select behavior)
    if (key.matchesSingle(_keyMap.open)) {
      return _open(key.matchesSingle(_keyMap.select));
    }

    return (this, null);
  }

  (FilePickerModel, Cmd?) _moveDown() {
    if (_files.isEmpty) return (this, null);

    var newSelected = _selected + 1;
    if (newSelected >= _files.length) {
      newSelected = _files.length - 1;
    }

    var newMin = _min;
    var newMax = _max;
    if (newSelected > _max) {
      newMin++;
      newMax++;
    }

    return (copyWith(selected: newSelected, min: newMin, max: newMax), null);
  }

  (FilePickerModel, Cmd?) _moveUp() {
    if (_files.isEmpty) return (this, null);

    var newSelected = _selected - 1;
    if (newSelected < 0) {
      newSelected = 0;
    }

    var newMin = _min;
    var newMax = _max;
    if (newSelected < _min) {
      newMin--;
      newMax--;
    }

    return (copyWith(selected: newSelected, min: newMin, max: newMax), null);
  }

  (FilePickerModel, Cmd?) _goToTop() {
    return (copyWith(selected: 0, min: 0, max: _height - 1), null);
  }

  (FilePickerModel, Cmd?) _goToLast() {
    if (_files.isEmpty) return (this, null);

    final newSelected = _files.length - 1;
    final newMax = newSelected;
    final newMin = (newMax - _height + 1).clamp(0, newMax);

    return (copyWith(selected: newSelected, min: newMin, max: newMax), null);
  }

  (FilePickerModel, Cmd?) _pageDown() {
    if (_files.isEmpty) return (this, null);

    var newSelected = _selected + _height;
    if (newSelected >= _files.length) {
      newSelected = _files.length - 1;
    }

    var newMin = _min + _height;
    var newMax = _max + _height;

    if (newMax >= _files.length) {
      newMax = _files.length - 1;
      newMin = (newMax - _height + 1).clamp(0, newMax);
    }

    return (copyWith(selected: newSelected, min: newMin, max: newMax), null);
  }

  (FilePickerModel, Cmd?) _pageUp() {
    if (_files.isEmpty) return (this, null);

    var newSelected = _selected - _height;
    if (newSelected < 0) {
      newSelected = 0;
    }

    var newMin = _min - _height;
    var newMax = _max - _height;

    if (newMin < 0) {
      newMin = 0;
      newMax = newMin + _height - 1;
    }

    return (copyWith(selected: newSelected, min: newMin, max: newMax), null);
  }

  (FilePickerModel, Cmd?) _goBack() {
    final parentDir = p.dirname(_currentDirectory);

    // Pop view state if available
    final List<ViewState> newStack;
    final int newSelected;
    final int newMin;
    final int newMax;

    if (_selectedStack.isNotEmpty) {
      final state = _selectedStack.last;
      newStack = _selectedStack.sublist(0, _selectedStack.length - 1);
      newSelected = state.selected;
      newMin = state.min;
      newMax = state.max;
    } else {
      newStack = [];
      newSelected = 0;
      newMin = 0;
      newMax = _height - 1;
    }

    return (
      copyWith(
        currentDirectory: parentDir,
        selectedStack: newStack,
        selected: newSelected,
        min: newMin,
        max: newMax,
      ),
      _readDir(parentDir, _showHidden),
    );
  }

  (FilePickerModel, Cmd?) _open(bool isSelect) {
    if (_files.isEmpty) return (this, null);

    final file = _files[_selected];
    var isDir = file.isDirectory;

    // Resolve symlinks for directory check
    if (file.isSymlink) {
      try {
        final resolvedPath = Link(file.entity.path).resolveSymbolicLinksSync();
        if (Directory(resolvedPath).existsSync()) {
          isDir = true;
        }
      } catch (_) {
        // Ignore resolution errors
      }
    }

    // Handle selection
    if (isSelect) {
      // File selection
      if (!isDir) {
        if (_fileAllowed) {
          if (canSelect(file.name)) {
            final selectedPath = p.join(_currentDirectory, file.name);
            return (
              copyWith(selectedPath: selectedPath, clearError: true),
              null,
            );
          } else {
            final msg = 'Selection disabled for ${file.name}';
            return (copyWith(errorMessage: msg), null);
          }
        } else {
          return (copyWith(errorMessage: 'File selection is disabled'), null);
        }
      }

      // Directory selection
      if (isDir) {
        if (_dirAllowed) {
          final selectedPath = p.join(_currentDirectory, file.name);
          return (copyWith(selectedPath: selectedPath, clearError: true), null);
        }
        // If dir selection is not allowed, we don't show an error here
        // because Enter will navigate into the directory below.
      }
    }

    // If it's not a directory, don't navigate
    if (!isDir) return (this, null);

    // Navigate into directory
    final newDir = p.join(_currentDirectory, file.name);

    // Push current view state
    final newStack = [..._selectedStack, ViewState(_selected, _min, _max)];

    return (
      copyWith(
        currentDirectory: newDir,
        selectedStack: newStack,
        selected: 0,
        min: 0,
        max: _height - 1,
        clearError: true,
      ),
      _readDir(newDir, _showHidden),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // Helpers
  // ─────────────────────────────────────────────────────────────────────────────

  /// Creates a command to read a directory.
  Cmd _readDir(String path, bool showHidden) {
    return Cmd(() async {
      try {
        final dir = Directory(path);
        var entities = await dir.list().toList();

        if (!showHidden) {
          entities = entities.where((e) {
            final name = p.basename(e.path);
            return !name.startsWith('.');
          }).toList();
        }

        return FilePickerReadDirMsg(_id, entities);
      } catch (e) {
        return FilePickerErrorMsg(_id, e.toString());
      }
    });
  }

  /// Checks if a file can be selected based on allowed types.
  bool canSelect(String fileName) {
    if (_allowedTypes.isEmpty) return true;

    for (final ext in _allowedTypes) {
      if (fileName.endsWith(ext)) return true;
    }
    return false;
  }

  /// Returns whether a file was selected on this message.
  ///
  /// Returns a tuple of (didSelect, path).
  (bool, String?) didSelectFile(Msg msg) {
    if (_files.isEmpty) return (false, null);

    if (msg is! KeyMsg) return (false, null);

    if (!msg.key.matchesSingle(_keyMap.select)) {
      return (false, null);
    }

    final file = _files[_selected];
    final isDir = file.isDirectory;
    final selectedPath = _selectedPath;

    if (isDir && _dirAllowed && selectedPath != null) {
      return (true, selectedPath);
    }

    if (!isDir && _fileAllowed && selectedPath != null) {
      if (canSelect(p.basename(selectedPath))) {
        return (true, selectedPath);
      }
    }

    return (false, null);
  }

  /// Returns whether a disabled file was selected on this message.
  (bool, String?) didSelectDisabledFile(Msg msg) {
    if (_files.isEmpty) return (false, null);

    if (msg is! KeyMsg) return (false, null);

    if (!msg.key.matchesSingle(_keyMap.select)) {
      return (false, null);
    }

    final file = _files[_selected];
    final fileName = file.name;

    if (!file.isDirectory && !canSelect(fileName)) {
      return (true, p.join(_currentDirectory, fileName));
    }

    return (false, null);
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // View
  // ─────────────────────────────────────────────────────────────────────────────

  /// Sets the height of the file picker.
  void setHeight(int h) {
    _height = h;
    _max = _min + _height - 1;
    if (_files.isEmpty) {
      _min = 0;
      _max = _height - 1;
      return;
    }
    if (_max >= _files.length) {
      _max = _files.length - 1;
      _min = (_max - _height + 1).clamp(0, _max);
    }
  }

  /// Sets the row width budget in cells (0 = unbounded). Rows
  /// ellipsize the file name (and symlink target) to fit.
  void setWidth(int w) {
    _width = w < 0 ? 0 : w;
  }

  @override
  String view() {
    if (_files.isEmpty) {
      return _styles.emptyDirectory
          .height(_height)
          .maxHeight(_height)
          .render('Bummer. No Files Found.');
    }

    final buffer = StringBuffer();

    for (var i = 0; i < _files.length; i++) {
      if (i < _min || i > _max) continue;

      final file = _files[i];
      final isSelected = i == _selected;
      final disabled = !canSelect(file.name) && !file.isDirectory;

      if (isSelected) {
        _renderSelectedRow(buffer, file, disabled);
      } else {
        _renderNormalRow(buffer, file, disabled);
      }

      buffer.writeln();
    }

    // Pad with empty lines to fill height
    final lines = buffer.toString().split('\n');
    for (var i = lines.length; i <= _height; i++) {
      buffer.writeln();
    }

    return buffer.toString();
  }

  void _renderSelectedRow(StringBuffer buffer, FileEntry file, bool disabled) {
    final content = StringBuffer();

    if (_showPermissions) {
      content.write(' ${file.permissions}');
    }

    if (_showSize) {
      content.write(_formatSize(file.size).padLeft(8));
    }

    final nameBudget = _nameBudget(_cursor.length + content.length + 1);
    final truncatedName = _truncateToBudget(file.name, nameBudget);
    content.write(' $truncatedName');

    if (file.isSymlink) {
      try {
        final target = Link(file.entity.path).targetSync();
        final suffix = ' ${Arrows.right} $target';
        final remaining = nameBudget < 0
            ? -1
            : nameBudget - Layout.visibleLength(truncatedName);
        if (remaining < 0 || remaining >= 4) {
          content.write(_truncateToBudget(suffix, remaining));
        }
      } catch (_) {
        // Symlink target may be unreadable; just skip showing it.
      }
    }

    if (disabled) {
      buffer.write(_styles.disabledCursor.render(_cursor));
      buffer.write(_styles.disabledSelected.render(content.toString()));
    } else {
      buffer.write(_styles.cursor.render(_cursor));
      buffer.write(_styles.selected.render(content.toString()));
    }
  }

  void _renderNormalRow(StringBuffer buffer, FileEntry file, bool disabled) {
    // Empty cursor space
    buffer.write(' ' * _cursor.length);

    if (_showPermissions) {
      buffer.write(' ${_styles.permission.render(file.permissions)}');
    }

    if (_showSize) {
      buffer.write(_styles.fileSize.render(_formatSize(file.size).padLeft(8)));
    }

    buffer.write(' ');

    Style style;
    if (disabled) {
      style = _styles.disabledFile;
    } else if (file.isDirectory) {
      style = _styles.directory;
    } else if (file.isSymlink) {
      style = _styles.symlink;
    } else {
      style = _styles.file;
    }

    final prefixWidth =
        _cursor.length +
        (_showPermissions ? 1 + file.permissions.length : 0) +
        (_showSize ? 8 : 0) +
        1;
    final nameBudget = _width > 0 ? _width - prefixWidth : -1;
    final truncatedName = _truncateToBudget(file.name, nameBudget);
    buffer.write(style.render(truncatedName));

    if (file.isSymlink) {
      try {
        final target = Link(file.entity.path).targetSync();
        final suffix = ' ${Arrows.right} $target';
        final remaining = nameBudget < 0
            ? -1
            : nameBudget - Layout.visibleLength(truncatedName);
        if (remaining < 0 || remaining >= 4) {
          buffer.write(_truncateToBudget(suffix, remaining));
        }
      } catch (_) {
        // Symlink may be broken or inaccessible.
      }
    }
  }

  /// Remaining cells for the file name after [prefixCells] cells
  /// of row prefix (cursor/permissions/size); -1 when unbounded.
  int _nameBudget(int prefixCells) => _width > 0 ? _width - prefixCells : -1;

  String _truncateToBudget(String text, int budget) {
    if (budget < 0) return text;
    if (budget == 0) return '';
    return Layout.truncate(text, budget);
  }

  /// Formats a file size in human-readable form.
  String _formatSize(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}K';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}M';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}G';
  }
}
