# pdf — conversione PDF (Scalfaro)

Copia pubblica del comando `pdf`. Converte slide Marp, Markdown, file Office e diagrammi PlantUML. Il materiale didattico resta nel progetto privato.

Sorgente unica: **`lezione.md`** (sintassi Marp, 16:9). L’agente **non** genera PDF: export a carico docente con il comando `pdf` (oppure l’estensione *Marp for VS Code*).

**Tema:** [`theme/scalfaro-marp.css`](theme/scalfaro-marp.css) (`theme: scalfaro`). In VS Code, `markdown.marp.themes` punta a quel file e `markdown.marp.html` vale `all`: senza HTML i `<div class="cols">` e gli schemi restano testo in slide.

Workspace **trusted**. Preview Marp (icona Marp sulla toolbar), non l’anteprima Markdown generica. Non aprire `lezione.md` in Documenti Google.

Export PDF, dalla cartella della lezione (quella che contiene `lezione.md`):

```powershell
pdf
```

Scrive `lezione.pdf` accanto al sorgente (deck Marp). Un Markdown normale, un file Word, Excel o PowerPoint, oppure un diagramma PlantUML, per nome:

```powershell
pdf -?
pdf .\esercizi.md -Pagine 1
pdf .\esercizi.md .\scheda.docx -Pagine 2
pdf .\*.docx
pdf .\diagramma.puml
pdf .\*.puml
```

I file Office li converte LibreOffice, già installato: Word, Excel e PowerPoint restano chiusi. Accetta anche `.doc`, `.xls`, `.ppt`, i file con macro e OpenDocument (`.odt`, `.ods`, `.odp`), `.rtf`. Un `.puml` diventa un PDF di una pagina accanto al sorgente: lo genera PlantUML. `-Pagine N` fa stare ogni documento in al massimo N pagine: il Markdown si rimpagina, i file Office si riducono. Le slide e i diagrammi non cambiano.

Una cartella (`pdf .\T3-1.1_digitale-bit-byte`) e `pdf -All` esportano solo i deck Marp. I `.puml` vanno indicati per nome. Lo script è [`export-marp-pdf.ps1`](export-marp-pdf.ps1).

## Requisiti

| Software | Ruolo |
|---|---|
| Windows PowerShell 5.1 | esegue lo script; è già in Windows |
| Node.js 18 o successivo | slide Marp, Markdown A4, adattamento pagine (`node`, `npm`) |
| Microsoft Edge o Google Chrome | motore dei PDF, slide e documenti |
| LibreOffice | Word, Excel, PowerPoint, OpenDocument, RTF |
| Java 11 o successivo | diagrammi PlantUML (`.puml`) |
| Graphviz (`dot`) | facoltativo: layout dei diagrammi. Senza, PlantUML usa il motore interno |

LibreOffice serve solo ai file Office. Java serve solo ai `.puml`. Edge è già presente in Windows 10 e 11. Le librerie Node (`@marp-team/marp-cli`, `marked`, `pdf-lib`, `puppeteer-core`) stanno in questa cartella: le scarica il pacchetto con `npm`. PlantUML (`vendor/plantuml.jar`) si scarica al primo `.puml`, o durante l’installazione.

## Installazione

Doppio clic su [`installa-pdf.cmd`](installa-pdf.cmd). Chiede l’amministratore, installa ciò che manca e registra `pdf` per tutti gli utenti e tutte le cartelle (`C:\Program Files\Scalfaro\bin` nel PATH di sistema).

Su un altro PC non copiare solo gli script: servi tutta la cartella, compresa `theme`. Lo zip pronto è [`pacchetto-pdf.zip`](pacchetto-pdf.zip) (lo rigenera [`prepara-pacchetto.ps1`](prepara-pacchetto.ps1)). Si estrae in `C:\Scripts\pdf` e si rilancia `installa-pdf.cmd`.

```powershell
.\installa-pdf.ps1 -Verifica
.\installa-pdf.ps1 -Completa
.\installa-pdf.ps1 -SoloComando
.\installa-pdf.ps1 -SenzaLibreOffice
.\installa-pdf.ps1 -Disinstalla
```

`-Disinstalla` toglie il comando dal PATH di sistema. Node.js e LibreOffice restano sul PC. Su un altro PC si copia l’intera cartella (script, `theme`, `package.json`): il tema sta accanto allo script. `pdf -All` percorre la knowledge base solo quando la cartella è ancora `operativo/_tools/presentazioni` dentro quel progetto. Una funzione `pdf` già presente nel profilo PowerShell di un utente ha la precedenza, solo per quell'utente.

## Front matter tipo

```markdown
---
marp: true
theme: scalfaro
paginate: true
size: 16:9
footer: I.I.S. E. Scalfaro · TPSIT 3E / 3N · T3-0.1
---

<!-- _class: lead -->
<!-- _paginate: false -->

# Titolo copertina
```

- Una slide = blocco tra `---`.
- Copertina: `<!-- _class: lead -->`.
- Colonne: `<div class="cols">` / `.card` / `.cols-3`.
- Riquadri: `.callout.warn` · `.ok` · `.later`.
- Schemi: classi `.flow`, `.layers`, `.blocks`, `.chain`. Disegno esterno solo come `![…](schema.svg)` o `.png` nella cartella. Niente SVG a coordinate nel Markdown.
- Codice: fence con linguaggio (`powershell`, `cpp`, …).
- Note docente: commento HTML dopo il contenuto della slide.

LAB/VER: niente deck, resta `traccia.md`. Non allegare `soluzioni.md`.

Corsi classe: INF 4O, INF 5M, TPSIT 3E, TPSIT 3N.
