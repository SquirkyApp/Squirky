func check(_ type: UInt32, _ code: Int, _ data: Int, _ subtype: Int16, _ expectedDirection: Int?, _ pressed: Bool = true) {
    let result = DeskBrightnessKey.decode(type: type, keyCode: code, data1: data, subtype: subtype)
    precondition(result?.direction == expectedDirection)
    if expectedDirection != nil { precondition(result?.pressed == pressed) }
}
check(10, 144, 0, 0, 1)
check(10, 145, 0, 0, -1)
check(11, 144, 0, 0, 1, false)
check(11, 145, 0, 0, -1, false)
check(14, 0, (2 << 16) | (0x0a << 8), 8, 1)
check(14, 0, (3 << 16) | (0x0b << 8), 8, -1, false)
check(14, 0, (3 << 16) | (0x0a << 8) | 1, 8, -1) // repeat flag
check(14, 0, (2 << 16) | (0x0c << 8), 8, nil)
check(14, 0, (2 << 16) | (0x0a << 8), 7, nil)
check(14, 0, (0 << 16) | (0x0a << 8), 8, nil) // volume stays separate
for code in [0, 122, 120, 107, 113] { // letters, F1/F2, F14/F15 pass through
    check(10, code, 0, 0, nil)
    check(11, code, 0, 0, nil)
}
for (code, direction) in [(107, -1), (113, 1)] {
    for type: UInt32 in [10, 11] {
        let result = DeskBrightnessKey.decode(type: type, keyCode: code, data1: 0, subtype: 0, alternateFunctionKeys: true)
        precondition(result?.direction == direction && result?.pressed == (type == 10))
    }
}
for code in [0, 122, 120] {
    precondition(DeskBrightnessKey.decode(type: 10, keyCode: code, data1: 0, subtype: 0, alternateFunctionKeys: true) == nil)
}
print("Brightness key decoding passed: dedicated/media down, up, repeat, and unrelated keys.")
