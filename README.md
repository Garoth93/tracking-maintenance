# Upkeep — manutenzioni e scadenze dei tuoi oggetti (iOS)

App iOS nativa (Swift + SwiftUI, grafica Material 3) per tenere il registro di
auto, moto, bici, sci, gomme, caldaia e qualunque oggetto abbia bisogno di
manutenzioni o scadenze. Sviluppata senza Mac: compilata e firmata da GitHub
Actions e installata sull'iPhone con **TestFlight**.

[![testflight](https://github.com/Garoth93/tracking-maintenance/actions/workflows/testflight.yml/badge.svg)](https://github.com/Garoth93/tracking-maintenance/actions/workflows/testflight.yml)
[![build-simulator](https://github.com/Garoth93/tracking-maintenance/actions/workflows/build-simulator.yml/badge.svg)](https://github.com/Garoth93/tracking-maintenance/actions/workflows/build-simulator.yml)
[![test-linux](https://github.com/Garoth93/tracking-maintenance/actions/workflows/test-linux.yml/badge.svg)](https://github.com/Garoth93/tracking-maintenance/actions/workflows/test-linux.yml)

## Cosa fa

- **Oggetti** di qualunque tipo, con contatore (km, uscite, ore…) aggiornabile in un tocco,
  campi personalizzati (targa, modello, misura gomme, DOT…), icona e colore.
- **Operazioni** per categoria: Tagliando, Cambio olio, Revisione, Assicurazione, Bollo,
  Cambio gomme, Sciolinatura, Affilatura lamine, Pulizia catena… con data, contatore,
  costo, note e campi propri (officina, compagnia, litri…).
- **Scadenze** solo dove servono: intervallo in mesi e/o contatore (es. tagliando ogni
  12 mesi o 15.000 km) oppure data impostata a mano (es. scadenza dell'assicurazione).
  Stato *in regola / a breve / scaduta*, barra di avanzamento e **stima della data**
  dai km medi. Promemoria con **notifiche locali**.
- **Componenti montabili**: le gomme (o le ruote della bici) sono oggetti a sé. Montale
  sull'auto: accumulano i km dell'auto finché restano montate. Montando le invernali
  le estive vengono smontate automaticamente; ognuna ha i suoi km e il suo storico.
- **Storico** per anno (operazioni, letture del contatore, montaggi) e **spese** per
  anno, mese, oggetto e tipo di operazione, con €/km.
- **Tutto parametrizzabile** dalle Opzioni: tipi di oggetto (unità, campi, componente
  sì/no) e tipi di operazione (a quali oggetti si applicano, intervallo, campi).
- **Intervallo per singolo oggetto**: es. assicurazione semestrale su un'auto e annuale sulla moto.
- **Scadenze a mano**, anche senza un'operazione precedente ("il bollo scade a marzo", "garanzia
  batteria fino al 2028"): si chiudono da sole quando registri l'operazione.
- **Cambio gomme stagionale**: con gomme estive e invernali indicate, ricorda l'obbligo invernale
  (invernali entro il 15/11, estive entro il 15/05) e fa il cambio in un tocco (monta, smonta,
  registra l'operazione con km e costo).
- **Libretto di manutenzione in PDF** per ogni oggetto: dati, scadenze, montaggi, spese, storico
  per anno e, se vuoi, le fatture e i documenti allegati in fondo. Anteprima, stampa, condivisione.
- Grafica **Material 3 Expressive**: forme che cambiano, indicatori ondulati, colori pieni per ogni
  oggetto, menu del pulsante +, barra di navigazione flottante.
- **Allegati**: fatture sulle operazioni, polizza/libretto/garanzia sugli oggetti. Scansione
  documento (PDF multipagina), foto, PDF da File o da *Condividi → Upkeep* in Mail/Safari.
  Anteprima, condivisione e stampa con l'anteprima di iOS.
- **Backup su iCloud Drive** automatico in *iCloud Drive › Backup › Upkeep* (visibile nell'app File):
  uno al giorno per 30 giorni più l'ultimo, scritto quando cambi qualcosa, quando chiudi l'app
  e in background. Foto e documenti allegati solo se li includi dalle Opzioni. Ripristino dalle
  Opzioni o proposto al primo avvio se l'app è vuota.
- Tema chiaro/scuro, colore principale a scelta (palette Material generata dal colore),
  backup completo o solo dati in un file, import ed export CSV delle operazioni.

Al primo avvio l'app è vuota con i tipi predefiniti; dalla home puoi caricare i
**dati di esempio** (auto con gomme estive/invernali, bici, sci, caldaia) per provarla.

## Struttura

```
apps/Upkeep/          app SwiftUI (project.yml per XcodeGen, Sources/, Resources/)
packages/UpkeepCore/  logica non grafica, testata con `swift test` anche su Linux
.github/workflows/    build-simulator, build-ipa, test-linux
CLAUDE.md             convenzioni e regole di lavoro per Claude Code
```

## Installare l'app sull'iPhone

**TestFlight** (normale): Actions › **testflight** › *Run workflow*, oppure un push
che tocca `apps/` o `packages/`. Il workflow firma l'app, la carica su App Store
Connect e dopo 5-30 minuti di elaborazione compare nell'app **TestFlight**
dell'iPhone (gruppo di test interno). Ogni ~60 giorni parte da solo per
rinnovare la build: TestFlight le fa scadere dopo 90 giorni.

**Sideloadly** (solo ripiego): Actions › **build-ipa** › artifact
`Upkeep-unsigned-ipa`, poi Sideloadly con il tuo Apple ID. Questa installazione
non ha il backup su iCloud (in Opzioni lo vedi come "non disponibile"): usa
*Backup completo* per salvare i dati a mano.

### Configurazione una tantum (già fatta)

- developer.apple.com: App ID `com.garoth93.upkeep` con **iCloud** e il container
  condiviso `iCloud.com.garoth93.backup` spuntato (niente App Group, niente push).
- App Store Connect: scheda dell'app con ID pacchetto `com.garoth93.upkeep`,
  gruppo TestFlight interno (ed eventualmente esterno, con le informazioni per i
  test e l'[informativa sulla privacy](PRIVACY.md)).
- Secrets della repo: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`
  (chiave API App Store Connect con ruolo Admin).

### Dati e backup

I dati stanno sull'iPhone, nella sandbox dell'app. Il backup automatico su
iCloud Drive (Opzioni › *Backup su iCloud*) li copia in *iCloud Drive › Backup ›
Upkeep*: se reinstalli l'app o cambi iPhone, al primo avvio Upkeep propone di
ripristinarli. Foto e documenti allegati vanno su iCloud solo se attivi
*Includi foto e documenti*.
