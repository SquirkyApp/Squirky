func near(_ actual: Double, _ expected: Double) { precondition(abs(actual - expected) < 0.000001) }
for (level, hardware, transmission) in [(0.0,0.0,0.1), (0.25,0,0.55), (0.5,0,1), (0.75,0.5,1), (1,1,1)] {
    let result = DeskBrightnessRange.levels(level, extended: true)
    near(result.hardware, hardware); near(result.transmission, transmission)
}
// Hardware readbacks preserve a low logical level only when explicitly supplied
// by the same-target refresh path. Cold starts and a changed target do not dim.
near(DeskBrightnessRange.logical(hardware: 0, extended: true, preserving: 0.25), 0.25)
near(DeskBrightnessRange.logical(hardware: 0.01, extended: true, preserving: 0.25), 0.25)
near(DeskBrightnessRange.logical(hardware: 0.02, extended: true, preserving: 0.25), 0.25)
near(DeskBrightnessRange.logical(hardware: 0.03, extended: true, preserving: 0.25), 0.515)
near(DeskBrightnessRange.logical(hardware: 0, extended: true), 0.5)
near(DeskBrightnessRange.logical(hardware: 0.6, extended: true, preserving: 0.25), 0.8)
for index in 0...100 {
    let hardware = Double(index) / 100
    let logical = DeskBrightnessRange.logical(hardware: hardware, extended: true)
    let enabled = DeskBrightnessRange.levels(logical, extended: true)
    near(enabled.hardware, hardware); near(enabled.transmission, 1) // enabling keeps appearance
    near(DeskBrightnessRange.logical(hardware: hardware, extended: false), hardware)
    let normal = DeskBrightnessRange.levels(hardware, extended: false)
    near(normal.hardware, hardware); near(normal.transmission, 1)
}
var previousHardware = 0.0, previousTransmission = 0.1
for index in 0...1000 {
    let state = DeskBrightnessRange.levels(Double(index)/1000, extended: true)
    precondition(state.hardware >= previousHardware && state.transmission >= previousTransmission)
    precondition((0...1).contains(state.hardware) && (0.1...1).contains(state.transmission))
    previousHardware = state.hardware; previousTransmission = state.transmission
}
print("Extended brightness range passed: boundaries, monotonicity, appearance preservation, cold start and refresh reconciliation.")
