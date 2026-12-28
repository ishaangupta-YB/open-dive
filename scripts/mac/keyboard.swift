import Carbon
func name(_ s: TISInputSource) -> String { unsafeBitCast(TISGetInputSourceProperty(s, kTISPropertyInputSourceID), to: CFString.self) as String }
print("now", name(TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()))
let all = TISCreateInputSourceList([kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource] as CFDictionary, false).takeRetainedValue() as! [TISInputSource]
print(all.map(name))
if let want = CommandLine.arguments.dropFirst().first, let s = all.first(where: { name($0) == want }) { print(TISSelectInputSource(s)); usleep(300000); print("now", name(TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue())) }
