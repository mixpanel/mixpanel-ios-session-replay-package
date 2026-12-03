//
//  MPIdentifier+Export.swift
//  MixpanelSessionReplay
//
//  Copyright © 2026 Mixpanel. All rights reserved.
//

// Lets an app name its views for remote masking rules with `import MixpanelSessionReplay`
// alone, without importing MixpanelSwiftCommon (2.2.0 or later), where the identifier API
// lives:
//
//   - SwiftUI:  `.mpIdentifier(_:)`
//   - UIKit:    `UIView.mpIdentifier`
//   - Rules:    `MPIdentifier` (`sanitized(_:)`, `maxLength`) and `MPIdentifierPattern`
//               (`matches(_:_:)`)
//
// This is a re-export of the declarations themselves, not a second copy, so an app that
// imports both modules sees one `mpIdentifier` and compiles without ambiguity. A second
// `mpIdentifier` declared here could not call the first (Swift has no module-qualified
// member syntax), and would be ambiguous for an app that imports both.
//
// The imports are scoped to the two enums on purpose: only the identifier API reaches the app,
// not the rest of MixpanelSwiftCommon (`MixpanelIdentity`, `MixpanelEventBridge`, ...). The
// SwiftUI and UIKit members come with the module and need no line of their own.
//
// `public` is spelled out because other files in this module use `internal import
// MixpanelSwiftCommon`, and the compiler rejects an implicit access level when the same
// module is imported at different levels across files.
@_exported public import enum MixpanelSwiftCommon.MPIdentifier
@_exported public import enum MixpanelSwiftCommon.MPIdentifierPattern
