# Core-only tooling

This directory is reserved for scripts that build and maintain DevKit Core.
It is never part of the runtime payload and is never shipped in an `.rms`
package. Its presence identifies a core checkout; a runtime package contains
`runtime.json` instead.
