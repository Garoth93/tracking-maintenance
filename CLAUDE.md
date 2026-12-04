# CLAUDE.md — regole di lavoro per questa repo

Repo di app iOS **native (Swift + SwiftUI)** personali, sviluppate senza Mac:
il codice viene scritto su Linux (Claude Code) e compilato **solo** su GitHub
Actions con runner macOS. Non vanno su App Store: l'app arriva sull'iPhone con
**TestFlight** (account Apple a pagamento, firma automatica in CI,
`testflight.yml`); il `.ipa` non firmato di `build-ipa.yml` resta come ripiego
per Sideloadly.

Stessa impostazione di `Garoth93/tessere-IOS` (TestFlight e backup iCloud:
procedure riusabili descritte nel suo CLAUDE.md), `Garoth93/montagna-360` e
`Garoth93/LTIDI-Last-Time-I-Did-It-IOS`.

## Vincoli fissi

- Nativo vero: Swift/SwiftUI. Niente WebView, niente framework cross-platform,
  salvo richiesta esplicita dell'utente.
- Nessun `.xcodeproj` committato: il progetto è generato in CI da
  `apps/<app>/project.yml` con XcodeGen. `.gitignore` lo esclude.
- La repo è **pubblica**: mai committare segreti, chiavi API, certificati,
  profili di provisioning, `.p8`, Team ID reali.
- **PRIVACY**: mai committare dati personali dell'utente (backup, targhe, nomi,
  fatture, foto) né nei test né negli esempi. I test usano i dati demo di
  `Defaults.demo` o dati sintetici (`... TEST`).
- Firma solo in `testflight.yml` (automatica, chiave API App Store Connect);
  Team ID solo nei secrets. `build-ipa.yml` compila senza firma
  (`CODE_SIGNING_ALLOWED=NO`) e firma ad-hoc con `Upkeep.sideload.entitlements`.
- iCloud solo come **backup in iCloud Drive** (niente CloudKit), vedi sotto.
- Non modificare impostazioni della repo o secrets: spiegare all'utente cosa
  configurare.

## Struttura repo

```
apps/<NomeApp>/            un'app per cartella
  project.yml              spec XcodeGen (target, bundle id, capability, Info.plist)
  Sources/                 codice SwiftUI dell'app (solo strato UI + glue)
  Resources/               Assets.xcassets e altre risorse
  <App>.entitlements       iCloud (firma TestFlight)
  <App>.sideload.entitlements  senza iCloud (firma ad-hoc di build-ipa.yml)
  Info.plist               GENERATO da XcodeGen (git-ignored)
packages/<NomePackage>/    Swift Package con la logica NON grafica
  Package.swift            tools-version 5.9, nessuna dipendenza da UIKit/SwiftUI
  Sources/<NomePackage>/   modelli, regole, persistenza (Foundation only)
  Tests/<NomePackage>Tests/ XCTest, eseguiti anche su Linux
scripts/                   asc_revoke_certs.py, asc_bundle_ids.py (usati da testflight.yml)
.github/workflows/         CI (vedi sotto)
.github/actions/setup-xcode/ composite action: seleziona Xcode, installa XcodeGen, genera il progetto
```

| App    | Package logica | Bundle ID              | Deployment target |
|--------|----------------|------------------------|-------------------|
| Upkeep | UpkeepCore     | `com.garoth93.upkeep`  | iOS 26.0 |

Nessun widget, nessun App Group. Capability dell'App ID: solo **iCloud** con il
container `iCloud.com.garoth93.backup`.

### Upkeep

Registro di manutenzioni e scadenze per oggetti (auto, moto, bici, sci, gomme,
caldaia…). Tutto parametrico: tipi di oggetto (unità del contatore, campi, flag
"componente montabile") e tipi di operazione (oggetti a cui si applicano,
intervallo mesi/contatore, campi).

Package `UpkeepCore` (tutto testato):

- `Models.swift` (`AppData`, `AppSettings` con decodifica tollerante),
  `Queries.swift` (contatori, montaggi: i componenti accumulano il contatore
  dell'oggetto su cui sono montati), `Deadlines.swift` (scadenze dall'ultima
  operazione di ogni coppia oggetto/tipo, stima della data dai km medi,
  promemoria), `Stats.swift`, `Timeline.swift`, `Actions.swift`, `Defaults.swift`
  (tipi predefiniti e dati demo), `Format.swift` (formati italiani),
  `Palette.swift` (palette Material 3 da colore seme, toni CIELAB).
- `Attachments.swift`: `Attachment` (PDF/immagini su oggetti e operazioni),
  `FullBackup` (dati + file base64), `BackupCodec` (legge tutti i formati).
- `CloudBackup.swift`: `BackupFile` (JSON versionato del backup iCloud),
  `CloudBackupPlan` (nomi, elenco, pulizia, file da caricare, impronta).
- Intervallo per oggetto: `Asset.intervalOverrides[typeID]` vince sull'intervallo
  del tipo (`AppData.interval(typeID:assetID:)`; intervallo vuoto = nessuna
  scadenza per quell'oggetto).
- Scadenze manuali: `Reminder` (`AppData.reminders`). Senza titolo = prossima
  scadenza del suo tipo: sostituisce quella calcolata e si chiude da sola quando
  si registra un'operazione di quel tipo con data ≥ creazione; con titolo =
  scadenza a sé, chiusa da "Fatto" o eliminata. `Deadline.source` dice da dove
  viene (`.operation`/`.reminder`).
- `Seasonal.swift`: regola italiana gomme invernali (15/11–15/04, tolleranza
  15/10 e 15/05, `ItalianTyreRule`), `Asset.season` (o dedotta dal nome),
  `seasonalSwaps` (host con le gomme della stagione sbagliata montate e un
  ricambio disponibile), `performSwap`. Rientra nei promemoria.
- `Report.swift`: `MaintenanceReport`, contenuto del libretto PDF (disegnato
  dall'app in `ReportPDF.swift` con UIGraphicsPDFRenderer, A4).

App (`apps/Upkeep/Sources`): `AppStore` (`@Observable @MainActor`,
`AppStore.shared`, un JSON in Application Support), una vista per schermata.
Grafica **Material 3 Expressive spinta** (non deve somigliare alle altre app):
palette da colore seme con croma alta (`MaterialScheme`), tipografia enfatizzata
(display/headline `.black`/`.heavy` in larghezza `.expanded`, `Theme.swift`),
libreria di forme polari con morphing (`ExpressiveShape`, `PolarShape`,
`MorphShape` in `Expressive.swift`; ogni oggetto ha la sua forma,
`Asset.shape`), progress ondulati lineari e circolari (`M3Progress`,
`ProgressRing`), loading indicator che cambia forma, FAB menu, gruppi di
pulsanti connessi, barra di navigazione flottante a pillola, card piene del
colore dell'oggetto, `scrollTransition`. Allegati: file in
Application Support/Upkeep/Attachments/<id>.<ext> (`AttachmentFiles`); i file
non più referenziati si cancellano solo all'avvio successivo (così "Annulla"
funziona). PDF e immagini arrivano anche da "Condividi → Upkeep"
(`CFBundleDocumentTypes` + `onOpenURL` → `IncomingFileSheet`).

### Backup iCloud Drive

Procedura di `Garoth93/tessere-IOS`: container **condiviso**
`iCloud.com.garoth93.backup`, sottocartella `Upkeep` (in File: *iCloud Drive ›
Backup › Upkeep*).

- `Upkeep.entitlements` (container + `CloudDocuments`) usato da
  `testflight.yml`; `Upkeep.sideload.entitlements` vuoto, preferito da
  `build-ipa.yml` (l'installazione Sideloadly non ha iCloud: l'app lo dice in
  Opzioni). `project.yml`: `SystemCapabilities` `com.apple.iCloud` e
  `com.apple.BackgroundModes`, `NSUbiquitousContainers` con
  `NSUbiquitousContainerName: Backup`, `UIBackgroundModes: [fetch]`,
  `BGTaskSchedulerPermittedIdentifiers: [com.garoth93.upkeep.backup]`.
- Sull'App ID (developer.apple.com) il container va spuntato a mano in
  iCloud › *Configure*: l'API non può farlo.
- File: `Upkeep-backup-yyyy-MM-dd.json` (uno al giorno, ultimi 30) +
  `Upkeep-backup-latest.json`, `BackupFile` con `version`, `app`,
  `exportedAt`, `includesAttachments`, `data` (oggetti, operazioni, letture,
  componenti e montaggi, tipi, impostazioni). Allegati in `Allegati/<id>.<ext>`
  **solo se** l'utente li include (Opzioni, default spento), caricati una volta
  sola. Nessun segreto nei dati dell'app (non ci sono token).
- I/O in `CloudBackupService.swift`: container risolto fuori dal main thread,
  `NSFileCoordinator`, segnaposto `.<nome>.icloud` scaricati con
  `startDownloadingUbiquitousItem`. Impronta del contenuto per non riscrivere
  se non è cambiato nulla; un'app vuota non sovrascrive mai i backup.
- Quando: dopo le modifiche (8 s), all'uscita in background,
  `.backgroundTask(.appRefresh)` ogni ~6 h.
- Ripristino: Opzioni › Ripristina (sostituisce i dati, con conferma) e
  guidato al primo avvio se l'app è vuota (chiesto una volta). Un backup senza
  allegati conserva gli allegati locali degli oggetti ripristinati.

## Convenzioni di codice

- Swift 5 language mode (`SWIFT_VERSION: 5.0` nel project.yml), tools-version
  5.9 nei package, in modo che Linux (`swift:6.0`) e Xcode 26 compilino lo
  stesso codice. Il package dichiara `.iOS(.v17)` come minimo.
- Logica, modelli e persistenza nel package: tipi `struct` value-type,
  `Codable`, `Equatable`, `Sendable`, senza `import SwiftUI`/`UIKit`.
  Tutto ciò che è testabile va lì e ha un test. Evitare nomi che collidono con
  Foundation (per questo il record si chiama `OperationRecord`).
- Nell'app: `@Observable` + `@MainActor`, iniettato con `.environment(...)`;
  stringhe UI e permessi (Info.plist) in italiano. Target iOS 26.0: API SwiftUI
  di iOS 26 senza `#available`.
- Nessuna dipendenza esterna salvo necessità motivata.
- Commit piccoli e descrittivi; niente identificatori di modello AI nei commit.

## Xcode e runner

- Runner: `macos-26`. Xcode fissato con `XCODE_VERSION: "26.6"` (SDK iOS 26.5)
  in ogni workflow e selezionato con `xcode-select`. Se GitHub ritira la
  versione, la composite action fallisce elencando le Xcode disponibili:
  aggiornare il valore in tutti i workflow e qui.
- Toolchain Linux per i test: immagine Docker `swift:6.0-noble`.
- XcodeGen e xcbeautify installati con Homebrew a ogni run.

## CI (GitHub Actions)

| Workflow | Trigger | Cosa fa |
|----------|---------|---------|
| `build-simulator.yml` | push su ogni branch, PR, manuale | `xcodebuild build` per iOS Simulator, senza firma: mostra gli errori di compilazione. |
| `test-linux.yml` | push su ogni branch, PR, manuale | `swift test` su ogni package in `packages/`. |
| `testflight.yml` | manuale, push su `main`/`claude/**` (solo `apps/`, `packages/`, il workflow), ogni ~60 giorni (1° dei mesi dispari, sul branch di default) | archive firmato + export App Store + upload su TestFlight. |
| `build-ipa.yml` | push su `main`/`claude/**`, manuale | ripiego Sideloadly: build Release senza firma, firma ad-hoc con `Upkeep.sideload.entitlements`, artifact `Upkeep-unsigned-ipa` (30 giorni). |

### TestFlight

Procedura identica a `Garoth93/tessere-IOS`:

- secrets della repo: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (chiave API
  App Store Connect, ruolo **Admin**; testo del `.p8` o base64),
  `APPLE_TEAM_ID`;
- App ID `com.garoth93.upkeep` (con iCloud e il container spuntati) e scheda
  App Store Connect creati a mano; i profili li crea
  `xcodebuild -allowProvisioningUpdates`;
- `project.yml` con firma vuota (la imposta il workflow da riga di comando),
  `SystemCapabilities` sul target, `UIRequiresFullScreen: true` (solo
  verticale, errore 90474), `ITSAppUsesNonExemptEncryption: false`, icona 1024
  senza trasparenza;
- build number = `github.run_number`; `MARKETING_VERSION` si alza a mano;
- step "App ID capabilities" (`scripts/asc_bundle_ids.py --delete-stale
  --icloud iCloud.com.garoth93.backup`) stampa capability e profili ed elimina
  quelli senza il container (Xcode li ricrea); il certificato di sviluppo creato
  sul runner viene revocato (`scripts/asc_revoke_certs.py`). Log nell'artifact
  `testflight-logs`;
- le build TestFlight scadono dopo 90 giorni: la schedulazione le rinnova.

### Come leggere i log di CI

Con gli strumenti GitHub MCP: `actions_list` con `list_workflow_runs`,
`list_workflow_jobs`, `get_job_logs` con `failed_only=true` e
`return_content=true`. Le annotazioni dei check run (`/check-runs/<job>/annotations`
dell'API pubblica) riportano gli errori Swift (`xcbeautify --renderer
github-actions`). I log raw di `xcodebuild` sono negli artifact
`xcodebuild-*-log-<App>` e `testflight-logs`.

## Regole di lavoro (per Claude)

1. Dopo **ogni push** controllare l'esito della CI e correggere da soli gli
   errori di compilazione fino a build verde. Mai dichiarare "funziona" se la
   CI non è verde: riportare l'esito reale con il link al run.
2. Non si può vedere l'interfaccia: nelle scelte grafiche ambigue usare il
   comportamento standard e dire all'utente cosa verificare sul telefono.
3. Commit piccoli e descrittivi. Mai segreti, mai dati personali. Mai toccare
   impostazioni repo o secrets: indicare all'utente cosa configurare.
4. I test del package si possono eseguire in locale con Docker:
   `docker run --rm -v "$PWD":/src -w /src swift:6.0-noble swift test --package-path packages/UpkeepCore`
   (avviare `dockerd` se non è attivo). L'app SwiftUI si compila solo in CI.
