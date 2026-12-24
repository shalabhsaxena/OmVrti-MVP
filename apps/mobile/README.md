# Mobile app — planned

The proposed Expo/React Native client for iOS and Android will use the shared authenticated REST API. `src/screens/` and `src/services/` contain comment-only filenames for the [mobile design](../../docs/SYSTEM_DESIGN.md#9-mobile-design). Empty `components`, `navigation`, `hooks`, `types` and `config` directories have `.gitkeep` markers to preserve module boundaries. No package manifest or runnable app exists here.

The existing [Expo PoC](../../ShalabhTesting/README-POC.md) is a separate simulator UI smoke test, not a backend-connected login. Native intent/share feasibility will need suitable development builds and physical devices; Expo Go does not prove that support.
