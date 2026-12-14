//
//  TDRestoration.h
//  In-process Audio Units wrapping the ShellacFilters declick and dehum DSP cores
//  from https://github.com/shaforostoff/shellacfilters (MIT).
//
//  The wrapper is adapted from EmbraceNG's RestorationAudioUnit.mm
//  (c) 2024 Ricci Adams, MIT / 1-clause BSD.
//
//  Sources/TangoDisplayObjC/shellac/*.{h,cpp} are verbatim copies of the portable
//  cores — update them by copying from upstream, not by editing.
//

#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>

NS_ASSUME_NONNULL_BEGIN

extern const OSType TDRestorationManufacturer;   // 'TgDs'
extern const OSType TDDeclickSubType;            // 'dclk'
extern const OSType TDDehumSubType;              // 'dhum'
extern const OSType TDRetuneSubType;             // 'rtun'

/// Upstream release the cores in `shellac/` were copied from, for the credit line in
/// the restoration popover. Bump it in the same edit as the pin in `shellac/README.md`
/// — they are the same fact, and this one is the copy a user can actually see.
extern NSString * const TDShellacFiltersVersion;

/// Parameter addresses the units publish. Swift writes values through
/// -[AUParameterTree parameterWithAddress:], so these are the contract.
///
/// Declick mirrors upstream's plug-in slots since ShellacFilters 1.1: only
/// Sensitivity, Model order, Decrackle and Deep top-band cleaning are reachable,
/// and every other knob is held at its default (declick::Params::restrictToControls).
/// Addresses 1–4 and 6 (Extent, Max repair, Depth, Passes, Dry/Wet) are retired.
typedef NS_ENUM(AUParameterAddress, TDDeclickParam) {
    TDDeclickParamSensitivity = 0,   // 0…1
    TDDeclickParamOrder       = 5,   // 64, 128 or 256 (snapped)
    TDDeclickParamDecrackle   = 7,   // switch, on from 0.5
    TDDeclickParamDeepTopBand = 8    // switch, on from 0.5
};

typedef NS_ENUM(AUParameterAddress, TDDehumParam) {
    TDDehumParamSensitivity = 0,     // 0…1
    TDDehumParamBandwidth   = 1,     // 0.1…5 Hz
    TDDehumParamSearchTo    = 2,     // 40…500 Hz
    TDDehumParamHarmonics   = 3,     // 1…8
    TDDehumParamFrequency   = 4,     // 0 = detect automatically, else Hz
    TDDehumParamRumbleHz    = 5      // 0 = off, else high-pass corner in Hz
    // 6 was Dry/Wet, retired upstream in ShellacFilters 1.1: the notches are always
    // fully applied. Bypass still runs the DSP with a wet mix of zero.
};

typedef NS_ENUM(AUParameterAddress, TDRetuneParam) {
    TDRetuneParamPercent   = 0       // speed change, -20…+20 %; 0 copies input to output
};

#ifdef __cplusplus
extern "C" {
#endif

/// Registers the declick, dehum and retune units with AudioComponent so they can be instantiated by
/// description. Idempotent. Returns NO if either component cannot be found
/// afterwards, in which case the caller should carry on without restoration.
extern BOOL TDRestorationRegister(void);

/// A new record means a new hum and a fresh pipeline: drops whatever either core
/// learned from the previous track. Retune starts the new track at its speed rather
/// than gliding to it. Safe to call with a nil or foreign unit.
extern void TDRestorationForgetTrack(AUAudioUnit * _Nullable unit);

/// Reads the opening of `fileURL` off-thread and pre-seeds dehum's line detector
/// with whatever it finds, so a track does not have to spend the acquisition time
/// (9 s at best, 43 s for a line only the coherence route can see) with the hum
/// still audible. No-op unless `unit` is the dehum unit, and skipped when the user
/// has pinned a frequency by hand. Supersedes any scout still in flight.
extern void TDRestorationScout(AUAudioUnit * _Nullable unit, NSURL * _Nullable fileURL);

/// The speed a track starts at from its foo_rubato RETUNE tag ("-1.72% to A=440"):
/// the tag's percent, or 0 when there is none, it is under 1 % either way, or it is
/// out of range. Wraps retune::tagPercent.
extern double TDRetuneTagPercent(NSString * _Nullable tag);

/// The pitch change a speed change makes, in cents.
extern double TDRetuneCents(double percent);

/// Parses a typed speed: a signed number in per cent ("+1.5", "-2", "1,5", "−2", "1.5%"),
/// or in cents with a c / ct / cents suffix ("-30c"). Clamped to -20…+20 %. NO for
/// anything that is not one plain number. Wraps retune::parseValue.
extern BOOL TDRetuneParse(NSString * _Nullable text, double * _Nullable outPercent);

/// Runs the cores over synthetic signals with known answers. Returns 0 on pass,
/// otherwise a bitmask: 1 = declick did not repair, 2 = dehum did not notch,
/// 4 = retune did not shift pitch and length.
/// Exercises the SSE2 path on x86_64 and the scalar path on arm64.
extern int TDRestorationSelfTest(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
