# iBuilderNX — Règles de développement et d'audit

## Symétrie et invariants avant correctif
- **Zéro rustine locale sur une famille de cas** : lorsqu'un bug touche un opcode, une règle de priorité de fichiers ou une machine à états, auditer immédiatement tous les cas frères avant d'éditer et poser un invariant ou helper central plutôt qu'un `if` ponctuel.
- **Alignement complet des contrats** : toute fonction qui prédit ou reflète le comportement d'un autre module (ex. `profile::pso_nowait_default` face à `shaderpack::top_up_pack` et `shaderpack::refresh_pack_tables`) doit reproduire l'ensemble de ses conditions (validation `refresh.txt`, limites de taille, tampons `refresh-applied.txt`, portée `packs_are_the_apps`), pas uniquement l'existence d'un fichier.
- **Relecture adverse avant les longues vérifications** : avant de lancer `scripts/gate-all.sh` ou `scripts/package-ipa.sh`, relire son propre diff pour vérifier la symétrie sur les variantes voisines (modes de liaison, types scalaires/vecteurs, ordre d'exécution).
- **Tests d'équivalence et matriciels** : privilégier des tests qui balaient les combinaisons critiques ou comparent directement le prédicteur au comportement réel plutôt que des tests sur un seul cas isolé.

## Côté iOS / Swift et moteur
- **Symboles moteur (`RTLD_LOCAL`)** : `host-prebuilt.dylib` est chargé avec `RTLD_LOCAL` ; côté Swift, toujours résoudre les exports `dm_*` / `mtl_*` via `ibuilder_host_symbol(...)` (jamais `dlsym(RTLD_DEFAULT, ...)` seul).
- **Vérifications Swift & l10n** : après modification de la logique Swift, lancer `scripts/gate-swift-tests.sh` (ou `scripts/gate-all.sh --no-tests`), et lancer `scripts/l10n-extract.sh && scripts/check-l10n.sh` dès qu'une chaîne localisée Swift est ajoutée ou modifiée.

## Contraintes du dépôt
- Ne jamais modifier `engine-patches/` (série livrée figée ; les correctifs suivants vont dans `engine-patches-next/`), `ios-app/HyperCore/System/SlotGames.swift`, ni `ios-app/HyperCore.xcodeproj` (généré par `xcodegen`).
- Ne jamais pousser (`git push`) vers le dépôt distant sans demande explicite de l'utilisateur.
- **Ne jamais générer d'IPA automatiquement** : toujours demander confirmation à l'utilisateur avant de lancer `scripts/package-ipa.sh`.

## Fork overlay — sinesterrr/iBuilder (personal fork)

This checkout is a personal fork of `Absenti/iBuilder` (`origin` = `sinesterrr/iBuilder`,
`upstream` = `Absenti/iBuilder`).  The upstream rules above still apply.  The fork adds one
feature requested by the owner (GameSir X5 Lite has no vibration motors but iOS reports
controller haptics, so game rumble must go to the iPhone Taptic Engine) plus CI that
auto-builds and publishes a personal IPA.  The CI exception is described below; it does
not change the rule for local agent actions (ask before running `scripts/package-ipa.sh`
locally, and do not `git push` locally without an explicit user request).

### Force iPhone rumble

- `ios-app/HyperCore/Support/PhoneRumbleFallback.h/.m`: C function
  `ibuilder_set_force_phone_rumble(BOOL)` + atomic flag.  When enabled it swizzles
  `GCController.haptics` getter with `method_setImplementation` to return `nil`; the engine
  host then sees zero controller haptics channels for player 0.  `ibuilder_force_phone_rumble()`
  reads the flag.  The flag is reset/disabled at boot from the per-game setting.
- `ios-app/HyperCore/Support/Bridging-Header.h` imports `PhoneRumbleFallback.h`.
- `ios-app/HyperCore/Library/GameSettingsCard.swift` (contains `GameSettingsFile`):
  - accepts `force_phone_rumble` values `0`/`1` (default `0`);
  - includes it in `keptAcrossProfiles` so it survives profile replacement;
  - renders an essential row after **Vibrations (Haptics)**: French source
    `Forcer les vibrations de l'iPhone`, caption explaining it uses the iPhone Taptic
    Engine and ignores controller rumble; options `Non`/`Oui`;
  - the row is embedded in both the main app GameSheet and exported player settings.
- `ios-app/HyperCore/Engine/ChainRunner.swift`: `bootNow` reads `force_phone_rumble` for
  `lastRunGameID` and calls `ibuilder_set_force_phone_rumble` before
  `ShaderPrep.quiesceForEnvironmentChange`; the engine host is `dlopen`ed later in
  `crates/ibuilder-pipeline/src/sys/boot.rs` stage 5.  Logs via `RunJournal` when active.
- Engine dependency: `engine-patches-next/0556-host-haptics-phone-fallback.patch` already
  contains the phone Taptic Engine fallback, but it only runs when player 0 has no
  controller haptics channels and `DM_PHONE_HAPTICS != 0`.  `phone_haptics` / **Vibrations
  (Haptics)** defaults to `1`; the Force iPhone rumble row therefore depends on Haptics
  staying enabled.  The fork intentionally does **not** modify `engine-patches/` or rebuild
  the prebuilt host; do not regress the `DM_PHONE_HAPTICS` string in the host.
- Localization is French-source (`keys.tsv` + all language `.strings`, including `fr`
  identity).  The fork strings are `Forcer les vibrations de l'iPhone` and its caption;
  keep every language file and `scripts/check-l10n.sh` consistent when editing them.

### Fork CI / publishing

- `.github/workflows/fork-build.yml`: runs on `xcode-27`; computes a fork version above
  max(upstream `MARKETING_VERSION`, latest `fork-v` release), edits
  `ios-app/project.yml` for that build, installs tools/deps, fetches app deps, downloads
  the latest upstream release IPA, runs `scripts/fetch-upstream-engine-inputs.sh`, runs
  `scripts/package-ipa.sh device`, verifies the renamed IPA, publishes a GitHub release
  with tag `fork-v<version>` and asset `iBuilder-<version>.ipa` (+ `.sha256`), then updates
  the personal SideStore `apps.json` via `scripts/update-source.py`.
- `scripts/fetch-upstream-engine-inputs.sh`: extracts `dm/`, `host-prebuilt.dylib`,
  `RyujinxShaderBridge.framework` and fonts from an official upstream release IPA into
  `target/engine-inputs`; synthesizes `dm/gfx/nvn/dmsh_chain.h`, `HOST-MANIFEST.txt`, and a
  matching `.bridge-stamp` so `package-ipa.sh` accepts the prebuilt bridge without
  rebuilding the engine host.  It verifies the host contains the current shader chain
  string and `DM_PHONE_HAPTICS`; the engine host is **not** rebuilt from patch sources.
- `.github/workflows/fork-sync.yml`: every 6h (`17 */6 * * *`) or manual dispatch, merges
  `Absenti/iBuilder` main into fork main.  A conflict stops the sync (fail loud; resolve by
  hand); after a successful merge it explicitly dispatches `fork-build.yml` (push from
  `GITHUB_TOKEN` alone would not trigger another workflow).
- `.github/workflows/fork-retry.yml`: watches completed `Fork Build IPA` runs; if the run
  was not successful and all jobs executed zero steps (GitHub runner-capacity cancellation,
  which can report conclusion `cancelled` or `failure`), it dispatches a fresh build,
  capped at 8 `Fork Build IPA` runs per SHA, and only when the SHA is still `main`.  Real
  build failures (steps > 0) are never retried automatically.
- `.github/actionlint.yaml` allows the custom `xcode-27` runner label for workflow linting.
- Personal SideStore source is the raw `apps.json` on the orphan-ish `sidestore` branch:
  `https://raw.githubusercontent.com/sinesterrr/iBuilder/sidestore/apps.json`
  (`sourceURL` in that file points there; identifier `dev.ibuilder.source.sinesterrr`,
  bundle id `dev.ibuilder.app`).  **Never merge `sidestore` into `main`**; the branch holds
  only the published source.  GitHub shows a recent-branch PR banner for it; ignore it.
- The fork's GitHub Actions publish IPAs automatically by design for the owner.  This is
  CI-only; local agents must still follow the confirmation rule above before building an
  IPA locally, and must not commit/push unrequested changes.

### Useful checks for fork changes

- `scripts/check-l10n.sh` after string changes; `scripts/gate-swift-tests.sh` for Swift;
  workflow YAML parse (and `actionlint` if installed); `python3 scripts/update-source.py`
  validation for `apps.json` changes if needed.  Do not run `scripts/package-ipa.sh` unless
  explicitly asked.
