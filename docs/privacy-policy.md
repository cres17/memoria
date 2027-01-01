# Memoria Privacy Policy

Last updated: August 27, 2026

This Privacy Policy explains how Memoria handles information when you use the app. The public copy is available at https://github.com/cres17/memoria/blob/main/docs/privacy-policy.md.

## Developer and Contact

- App: Memoria
- Developer: Memoria project (cres17)
- Privacy and support contact: https://github.com/cres17/memoria/issues

## Information We Access or Process

Memoria is a photo editing app. The app may access or process:

- Photos selected by the user from the device photo library
- Edited image files exported by the user
- Custom filter files, LUT files, and thumbnails generated inside the app
- Device or advertising data processed by advertising SDKs if ads are enabled
- Crash, diagnostics, or performance data if provided by integrated platform or SDK services

Memoria does not require users to create an account.

## How We Use Information

We use photos and generated filter data to:

- Let users select, edit, and export photos
- Generate custom filters from a selected style image
- Store user-created filters locally in app storage
- Save edited images to the user's photo library when requested
- Show ads if advertising features are enabled
- Improve app stability and performance if diagnostics are collected

## Photo Data

Basic editing uses the operating system's system photo picker and does not require access to the user's full photo library. Full-library permission may be requested only when the user explicitly opens the recent-photo browser. Selected photos are used for photo editing and filter generation, and photo processing happens on the user's device.

Custom filters, LUT files, metadata, and thumbnails may be stored in the app's internal storage. Users can remove this data by deleting custom filters, clearing app data where available, or uninstalling the app.

## Advertising and Third-Party SDKs

The current v1 release is ad-free. Release builds do not initialize the bundled advertising SDK and do not request or display advertising. Any later advertising release requires a separate policy revision, store privacy declarations, production unit IDs, and an explicit release-configuration change.

## Error Reports (Optional)

If the build is configured with an error-reporting service and the user turns on "Send error reports" in Settings, Memoria sends an error report when the app fails. The setting is off by default and no report is sent before the user turns it on. A report contains the error type, a shortened error message with file paths, web addresses, e-mail addresses and long numbers removed, the code locations (file name and line) of the failure, the app version, and the operating system name. It does not contain photos, edit data, file paths, a user identifier, or the diagnostics log. The receiving service may see the network address of the request; the project is expected to be configured not to store it. The user can turn the setting off at any time.

## Remote Settings

Memoria periodically downloads a small public settings file (feature on/off switches) from a fixed web address. The request carries no photos, identifiers, or account data, but, as with any web request, the hosting service can see the device's network address. If the download fails, the app keeps working with its last known settings.

## Data Sharing

If the user writes feedback from Settings, the text goes only where the screen says: a prefilled GitHub issue that the user posts themselves and that is public, or the developer's feedback form if one is configured. The form receives the kind of feedback, the text, an e-mail address if the user enters one, and the app version and device type unless the user turns that off. Photos are never attached.

A filter the user made can be turned into a text code to copy or send. The code contains the filter's colors, texture, strength, and name. It does not contain the reference photos or any thumbnail, and nothing is sent unless the user sends it.

The user can remove every unsaved edit with "Clear edit history" in Settings.

Memoria does not sell or share user photos. The current release does not transmit photos, generated filters, or local diagnostic logs to a server.

## Data Retention and Deletion

Photo edits and custom filters stored locally remain on the device until the user deletes them, clears app data, or uninstalls the app. Memoria does not currently provide user accounts, so there is no account deletion flow.

For privacy requests, use the official issue tracker at https://github.com/cres17/memoria/issues. Do not attach private photos to a report.

## Security

We use reasonable technical and organizational measures to protect user data. However, no method of storage or transmission is completely secure.

## Children

Memoria is not directed to children. If the target audience selection changes to include children, this policy, advertising settings, and store declarations must be updated to comply with applicable child privacy and family policies.

## Changes to This Policy

We may update this Privacy Policy from time to time. Updates will be posted at the public URL used in the store listing.

## Official References Used

- Google Play Developer Program Policy, privacy policy requirements: https://support.google.com/googleplay/android-developer/answer/16329168
- Google Play Data safety section: https://support.google.com/googleplay/android-developer/answer/10787469
- App Store Connect App Privacy: https://developer.apple.com/help/app-store-connect/reference/app-privacy
- App Store Connect Manage App Privacy: https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy
