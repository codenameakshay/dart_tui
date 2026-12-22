// coverage:ignore-file
// Windows-only (Win32 FFI) code. The coverage floor is measured on Linux and
// macOS, where none of it runs; test/service_file_access_test.dart runs it on
// the Windows CI runner.
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

const int _tokenQuery = 0x0008; // TOKEN_QUERY
const int _tokenUser = 1; // TokenUser
const int _sddlRevision = 1; // SDDL_REVISION_1
const int _dacl = 0x0004; // DACL_SECURITY_INFORMATION
const int _fileObject = 1; // SE_FILE_OBJECT
const int _genericWrite = 0x40000000;
const int _readControl = 0x00020000;
const int _createNew = 1; // CREATE_NEW: fails when the file exists
const int _attributeNormal = 0x80;
const int _invalidHandle = -1;

/// SECURITY_ATTRIBUTES
final class _SecurityAttributes extends Struct {
  @Uint32()
  external int length;
  external Pointer<Void> descriptor;
  @Int32()
  external int inherit;
}

final DynamicLibrary _k32 = DynamicLibrary.open('kernel32.dll');
final DynamicLibrary _advapi = DynamicLibrary.open('advapi32.dll');

final _currentProcess =
    _k32.lookupFunction<IntPtr Function(), int Function()>('GetCurrentProcess');
final _closeHandle = _k32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
final _localFree = _k32.lookupFunction<Pointer<Void> Function(Pointer<Void>),
    Pointer<Void> Function(Pointer<Void>)>('LocalFree');
final _createFile = _k32.lookupFunction<
    IntPtr Function(Pointer<Utf16>, Uint32, Uint32,
        Pointer<_SecurityAttributes>, Uint32, Uint32, IntPtr),
    int Function(Pointer<Utf16>, int, int, Pointer<_SecurityAttributes>, int,
        int, int)>('CreateFileW');
final _writeFile = _k32.lookupFunction<
    Int32 Function(
        IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
    int Function(
        int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('WriteFile');
final _openToken = _advapi.lookupFunction<
    Int32 Function(IntPtr, Uint32, Pointer<IntPtr>),
    int Function(int, int, Pointer<IntPtr>)>('OpenProcessToken');
final _tokenInformation = _advapi.lookupFunction<
    Int32 Function(IntPtr, Int32, Pointer<Void>, Uint32, Pointer<Uint32>),
    int Function(
        int, int, Pointer<Void>, int, Pointer<Uint32>)>('GetTokenInformation');
final _sidToString = _advapi.lookupFunction<
    Int32 Function(Pointer<Void>, Pointer<Pointer<Utf16>>),
    int Function(
        Pointer<Void>, Pointer<Pointer<Utf16>>)>('ConvertSidToStringSidW');
final _toDescriptor = _advapi.lookupFunction<
        Int32 Function(
            Pointer<Utf16>, Uint32, Pointer<Pointer<Void>>, Pointer<Uint32>),
        int Function(
            Pointer<Utf16>, int, Pointer<Pointer<Void>>, Pointer<Uint32>)>(
    'ConvertStringSecurityDescriptorToSecurityDescriptorW');
final _fromDescriptor = _advapi.lookupFunction<
        Int32 Function(Pointer<Void>, Uint32, Uint32, Pointer<Pointer<Utf16>>,
            Pointer<Uint32>),
        int Function(
            Pointer<Void>, int, int, Pointer<Pointer<Utf16>>, Pointer<Uint32>)>(
    'ConvertSecurityDescriptorToStringSecurityDescriptorW');
final _securityInfo = _advapi.lookupFunction<
    Uint32 Function(
        IntPtr,
        Int32,
        Uint32,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>),
    int Function(
        int,
        int,
        int,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>)>('GetSecurityInfo');

/// Creates the file [path] with [bytes], open to the current user only.
///
/// The access rules are part of the creation, so the file never exists with
/// other ones: not with those of its folder, and not for a moment. They do not
/// change with those of the folder later, and a rename on the same disk keeps
/// them. Administrators can still take the file over, as root can on POSIX.
///
/// Returns false when [path] exists, when the disk does not keep access rules
/// (FAT, some network drives), or when a call fails. Then [bytes] were not
/// written, or only to a file with these rules. Delete what is left of it.
bool writePrivateWindowsFile(String path, Uint8List bytes) => using((arena) {
      final sid = _currentUser(arena);
      if (sid == null) return false;
      // One entry, full access for the user; P: nothing is inherited.
      final rules = 'O:${sid}D:P(A;;FA;;;$sid)'.toNativeUtf16(allocator: arena);
      final descriptor = arena<Pointer<Void>>();
      if (_toDescriptor(rules, _sddlRevision, descriptor, nullptr) == 0) {
        return false;
      }
      arena.using(descriptor.value, _localFree);
      final attributes = arena<_SecurityAttributes>();
      attributes.ref
        ..length = sizeOf<_SecurityAttributes>()
        ..descriptor = descriptor.value
        ..inherit = 0;

      final handle = _createFile(
          _longPath(path).toNativeUtf16(allocator: arena),
          _genericWrite | _readControl,
          0, // shared with nobody while it is written
          attributes,
          _createNew,
          _attributeNormal,
          0);
      if (handle == _invalidHandle) return false;
      try {
        // A disk without access rules ignores them, and creates the file all
        // the same.
        final wanted = _describe(arena, descriptor.value);
        if (wanted == null || _rulesOf(arena, handle) != wanted) return false;
        final data = arena<Uint8>(bytes.length)
          ..asTypedList(bytes.length).setAll(0, bytes);
        final written = arena<Uint32>();
        return _writeFile(handle, data, bytes.length, written, nullptr) != 0 &&
            written.value == bytes.length;
      } finally {
        _closeHandle(handle);
      }
    });

/// The security identifier (SID) of the user this process runs as. An elevated
/// process and a normal one of the same user have the same.
String? _currentUser(Arena arena) {
  final token = arena<IntPtr>();
  if (_openToken(_currentProcess(), _tokenQuery, token) == 0) return null;
  try {
    // TOKEN_USER is a pointer to the SID, its attributes, and then the SID,
    // which has at most 68 bytes.
    const size = 128;
    final user = arena<Uint8>(size);
    if (_tokenInformation(
            token.value, _tokenUser, user.cast(), size, arena<Uint32>()) ==
        0) {
      return null;
    }
    final text = arena<Pointer<Utf16>>();
    if (_sidToString(user.cast<Pointer<Void>>().value, text) == 0) return null;
    arena.using(text.value.cast<Void>(), _localFree);
    return text.value.toDartString();
  } finally {
    _closeHandle(token.value);
  }
}

/// The access rules of the open file [handle], as [_describe] writes them.
String? _rulesOf(Arena arena, int handle) {
  final descriptor = arena<Pointer<Void>>();
  if (_securityInfo(handle, _fileObject, _dacl, nullptr, nullptr, nullptr,
          nullptr, descriptor) !=
      0) {
    return null;
  }
  arena.using(descriptor.value, _localFree);
  return _describe(arena, descriptor.value);
}

/// The access rules in [descriptor] as text (SDDL). Windows writes some users
/// by an alias, so compare only texts that both come from here.
String? _describe(Arena arena, Pointer<Void> descriptor) {
  final text = arena<Pointer<Utf16>>();
  if (_fromDescriptor(descriptor, _sddlRevision, _dacl, text, nullptr) == 0) {
    return null;
  }
  arena.using(text.value.cast<Void>(), _localFree);
  return text.value.toDartString();
}

/// [path] in the form that has no limit of 260 characters.
String _longPath(String path) {
  if (path.startsWith(r'\\?\') || path.startsWith(r'\\.\')) return path;
  final full = p.windows.normalize(p.absolute(path));
  return full.startsWith(r'\\')
      ? r'\\?\UNC\' + full.substring(2)
      : r'\\?\' + full;
}
