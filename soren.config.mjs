// soren.config.mjs — QA suites for KeyStone.
//
// Run:   node ../_shared/soren/soren.mjs run KeyStone
//        node ../_shared/soren/soren.mjs run KeyStone keyboard
//
// Simulator suites run in the QA guest, never on this Mac (see ~/.soren/vm.json).
export default {
  name: 'KeyStone',
  suites: {
    // KeyStoneCore: autocorrect, swipe decoding, learning, next-word prediction, Pro grants, and the typing simulator that
    // holds the measured word-error rate (TypingModelTests). Pure Swift, no simulator.
    core: {
      type: 'cmd',
      cmd: 'swift',
      args: ['test'],
      cwd: 'Packages/KeyStoneCore',
      description: 'KeyStoneCore package tests (autocorrect, swipe, learning, typing-accuracy simulator)',
      tags: ['regression'],
    },

    // The keyboard's own code (key grid, touch handling, view controller) compiled into a test bundle and typed on through a
    // fake text field: rollover order, autocorrect and its undo, missed spaces, the numbers page returning to letters,
    // sliding from 123, the space-bar cursor, swipe typing, field types, light and dark keys, keyboard height.
    keyboard: {
      type: 'xcodebuild-test',
      project: 'KeyStone.xcodeproj',
      scheme: 'KeyStoneKeyboardTests',
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0',
      xcodegen: true,
      description: 'Keyboard logic and touch handling on a fake text field (typing order, pages, cursor, swipe, appearance)',
      tags: ['regression'],
    },

    // The app and the keyboard extension still compile for iOS, warnings as errors.
    ios: {
      type: 'xcodebuild-test',
      action: 'build',
      project: 'KeyStone.xcodeproj',
      scheme: 'KeyStone',
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0',
      xcodegen: true,
      description: 'iOS build gate (app + keyboard extension)',
    },

    // The Miller Suite project signs with the Suite entitlements and only uses CloudKit when they carry iCloud. A mismatch traps at
    // launch on a real iPhone and nowhere else (1.0.3 build 74). The open-source project and the keyboard have none of it. Generates
    // both projects in temp copies; needs only xcodegen.
    'suite-entitlements': {
      type: 'cmd',
      cmd: 'sh',
      args: ['Tools/test-suite-entitlements.sh'],
      description: 'Suite build: signed entitlements match the code (CloudKit launch trap)',
      tags: ['regression'],
    },

    // NOTE: the plans screen of the App Store build (SuiteTests, UITests/PaywallLayoutTests, ReviewShotUITests) needs the private Suite
    // inputs: Tools/test-suite-app.sh. UITests/KeyboardProbeTests drives the real keyboard through Settings and is a capture and
    // probe rig with few assertions. None of these are declared here because `soren run KeyStone` runs every declared suite.
    // The exception is ClipboardDragTests, which drags entries in the real keyboard and asserts the saved order. GitHub runs it on
    // every change to the keyboard (.github/workflows/keyboard.yml); Tools/test-clipboard-drag.sh runs the same thing by hand.
  },

  release: { requireGreen: ['core', 'keyboard', 'ios', 'suite-entitlements'] },
};
