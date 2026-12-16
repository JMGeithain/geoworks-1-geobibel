; SPDX-License-Identifier: MIT
; GeoBibel fuer GeoWorks Ensemble 1.2 (pcgeos-1-sdk-v2)
; Bibelleser mit zwei Uebersetzungen nebeneinander:
; Luther 1912 (links) und Elberfelder 1905 (rechts), versweise synchron.
; Texte: BIBEL.DAT (siehe tools/build_bibel_dat.py), beide gemeinfrei.
;
; Alle Texte zeichnet die GeoWorks-Systemschrift Berkeley (Font-ID 0202h)
; ueber GrSetFont/GrSetTextColor/GrDrawText. Umlaute als GEOS-Bytes
; (MacRoman: ae=8Ah oe=9Ah ue=9Fh Ae=80h Oe=85h Ue=86h sz=A7h).
; Textbreiten werden mit einer Zeichentabelle geschaetzt (das SDK belegt
; keine Textbreiten-API), eher konservativ, damit Zeilen nicht ueberlaufen.
;
; Kein Poll-Tick: Neuzeichnung nur bei Expose und Bedienaktionen,
; daher kein Flackern. Die Stichwortsuche laeuft synchron und zeichnet
; alle 64 Kapitel einen Fortschritt (in DOSBox wenige Sekunden).
;
; Zielprofil des SDK: Ensemble 1.2, Kernel 622.3, UI 693.0, CPU 8086.
; Dokumentierte Kernel-Ordinale (SDK-API-Referenz):
;   0 MemAlloc, 2 MemFree, 5/6 MemLock/MemUnlock,
;   211/212 GrCreateState/GrDestroyState,
;   330 GrDrawText,
;   336 GrFillRect, 355 GrSetAreaColor, 359 GrSetTextColor,
;   366 GrSetFont, 440 GrGetWinBounds, 446/447 GrBegin/EndUpdate,
;   489 ObjCallSuperNoLock.
; Annahmen (siehe README):
;   - BIBEL.DAT Version 2 ueber DOS INT 21h (Oeffnen/Lesen/
;     Schliessen). GEOS FileOpen erzeugte auf Johannes' System
;     einen Systemdialog, GEOS FileRead/FilePos stuerzten bei
;     grosser Dateiposition mit Division durch 0 im Kernel ab;
;     positioniert wird nur durch Vorwaerts-Lesen, Rueckwaerts
;     per Neuoeffnen (kein Seek).
;     Kein gecachter Index, keine gecachte Buchtabelle: Jeder
;     Datensatz wird ueber seinen Indexeintrag frisch positioniert
;     und per Kopf (Buch/Kapitel/Uebersetzung/Verszahl/Laengen)
;     plus CRC16 des Rohtexts verifiziert, bevor er angezeigt
;     wird. Bei Abweichung ein Neuversuch mit frisch geoeffneter
;     Datei, danach klare Meldung statt falschem Text.
;     BIBEL.DAT liegt in GEOWORKS\DOCUMENT\BIBEL (App in WORLD),
;     WORLD ist nur Rueckfall. Absolute Pfade zuerst.
;   - Puffer per MemAlloc, fest+gesperrt angefordert und fuer die
;     Lebensdauer der App gesperrt gehalten (Segmente werden nie
;     ueber ein MemUnlock hinaus weiterverwendet - das war die
;     Wurzel der Fehler auf Johannes' System: bewegliche Puffer
;     mit Buchtabelle/Index/Dateiposition wurden nach dem
;     Entsperren ueber alte Segmentwerte gelesen).
;   - Tastatur-/Mausnachrichten 007Bh/00C3h wie in den anderen Apps
;     (CX=Zeichen bzw. CX/DX=Position, Pfeile VC 90h..93h).
;   - Uhrzeit fuer die Tasten-Entprellung ueber DOS INT 21h AH=2Ch.
%include "ensemble12.inc"

%define PROCESS_CLASS   0x40
%define FONT_BERKELEY   0x0202

; Farben (Palettenindizes: 0=schwarz, 4=dunkelrot, 7=hellgrau,
; 8=dunkelgrau, 12=hellrot, 14=gelb, 15=weiss)
%define COL_BLACK 0
%define COL_RED   4
%define COL_GREY  7
%define COL_DGREY 8
%define COL_HILITE 14
%define COL_WHITE 15

; Modi
%define MODE_READ   0
%define MODE_BOOKS  1
%define MODE_HITS   2
%define MODE_SEARCH 3

; Puffer im MemAlloc-Segment (57.344 Byte). Die ersten 4 KB bleiben
; frei: Schreiben an Offset 0 des Blocks zerstoert offenbar den
; Blockkopf/Handle (DOSBox-Test: naechster Dateizugriff stuerzte mit
; "bad handle" ab).
%define BUF_L      0x1000       ; Luther-Rohtext Kapitel (16 KB)
%define BUF_E      0x5000       ; Elberfelder-Rohtext (16 KB)
%define BUF_COMP   0x9000       ; komprimiertes Kapitel (8 KB)
%define BUF_HITS   0x5c00       ; im 2. Segment: 400 Treffer a 36 Byte
%define BUF_STAGE  0x1000       ; im 2. Segment: frei (frueher Index-Cache)
%define ALLOC2_SIZE 0x9600
%define HIT_SIZE   36
%define HIT_MAX    400
%define SCR_INPUT  0xd900       ; Eingabetext (64)
%define SCR_STATUS 0xd940       ; Statustext (96)
%define SCR_TERMS  0xd9a0       ; Suchbegriffe, NUL-getrennt (128)
%define SCR_NORM1  0xda20       ; normalisierter Buchname Eingabe (48)
%define SCR_NORM2  0xda50       ; normalisierter Buchname Tabelle (48)
%define SCR_HDR    0xdb50       ; Datei-/Datensatzkopf (16)
%define SCR_IDX    0xdb60       ; Indexeintrag (16)
%define SCR_LINE   0xdb80       ; Zeilenpuffer (128)
%define ALLOC_SIZE 0xe000

; Zustand im DGROUP (SDK: 256 Byte, Prozessklasse 40h, Methoden bis 82h,
; Arbeitsbereich ab 88h wie in den anderen Apps)
%define ST_WIN      0x88        ; dw Fensterhandle
%define ST_GSTATE   0x8a        ; dw GState
%define ST_W        0x8c        ; dw Fensterbreite
%define ST_H        0x8e        ; dw Fensterhoehe
%define ST_MAGIC    0x90        ; db 0A5h = initialisiert
%define ST_MODE     0x91        ; db MODE_*
%define ST_BOOK     0x92        ; db Buch 0..65
%define ST_CHAP     0x93        ; db Kapitel 1..
%define ST_TOPVERSE 0x94        ; db oberster Vers
%define ST_HILITE   0x95        ; db hervorgehobener Vers, 0=keiner
%define ST_COLS     0x96        ; db Spaltenwunsch 1/2
%define ST_INMODE   0x97        ; db 0=Stelle, 1=Wort
%define ST_INLEN    0x98        ; db Eingabelaenge
%define ST_DATOK    0x99        ; db 0=ok, 1=fehlt, 2=Speicher, 3=beschaedigt
%define ST_FSIZE    0x9a        ; db Berkeley-Punktgroesse Text
%define ST_TCOL     0x9b        ; db Textfarbe
%define ST_TX       0x9c        ; dw Textcursor x
%define ST_TY       0x9e        ; dw Textcursor y (Oberkante)
%define ST_BUFSEG   0xa0        ; dw MemAlloc-Segment
%define ST_MEMHANDLE 0xa2       ; dw MemAlloc-Handle
%define ST_HANDLE   0xa4        ; dw Datei-Handle
%define ST_LASTKEY  0xa6        ; db letzte Taste (Entprellung)
%define ST_PAGEVERSES 0xa7      ; db Verse auf letzter Seite
%define ST_LASTKEY_CS 0xa8      ; dd Zeitpunkt letzte Taste (Hundertstel)
%define ST_VERSECOUNT 0xac      ; db Verse im Kapitel (max. beider)
%define ST_HITCOUNT 0xad        ; dw gespeicherte Treffer
%define ST_HITMORE  0xaf        ; db 1 = mehr Treffer als gespeichert
%define ST_HITTOP   0xb0        ; dw oberster Treffer in Liste
%define ST_HITSEL   0xb2        ; dw ausgewaehlter Treffer
%define ST_SELBOOK  0xb4        ; db Auswahl in Buchliste
%define ST_TERMCOUNT 0xb5       ; db Anzahl Suchbegriffe
%define ST_T1       0xb6        ; dw Arbeitsvariablen
%define ST_T2       0xb8
%define ST_T3       0xba
%define ST_FR_SEG   0xbc        ; dw file_read: Zielsegment
%define ST_TXSEG    0xbc        ; dw Alias: Quellsegment text_buf (nie gleichzeitig)
%define ST_SEARCHCHAP 0xbe      ; dw Suche: aktuelles Kapitel (Alias T5)
%define ST_HITTOTAL 0xc0        ; dw Suche: Treffer gesamt (Alias T6)
%define ST_T7       0xc2        ; dw Arbeitsvariable (komp. Laenge)
%define ST_T8       0xc4        ; dw Arbeitsvariable (Rohlaenge)
%define ST_TEXTY    0xc6        ; dw Oberkante Textbereich
%define ST_TEXTBOT  0xc8        ; dw Unterkante Textbereich
%define ST_COLW     0xca        ; dw Spaltenbreite
%define ST_LH       0xcc        ; dw Zeilenhoehe
%define ST_RAWL     0xce        ; dw Rohlaenge Luther-Kapitel
%define ST_RAWE     0xd0        ; dw Rohlaenge Elberfelder-Kapitel
%define ST_TOTALCH  0xd2        ; dw Kapitel gesamt (1189)
%define ST_PATHIDX  0xd4        ; db erfolgreicher Pfad (0FFh=keiner)
%define ST_LD_CHAP 0xd5         ; db Zielkapitel des Ladevorgangs
%define ST_TWOCOL   0xd6        ; db 1=zweispaltig aktiv
%define ST_LASTPAGE 0xd7        ; db 1=letzte Seite erreicht
%define ST_BUFSEG2  0xd8        ; dw 2. MemAlloc-Segment (Index+Treffer)
%define ST_MEMHANDLE2 0xda      ; dw 2. MemAlloc-Handle
%define ST_LD_BOOK 0xdc         ; db Zielbuch des Ladevorgangs
%define ST_STATUSCOL 0xdd       ; db Statusfarbe
%define ST_BTNW     0xde        ; dw Schaltflaechenbreite
%define ST_WV_PTR   0xe0        ; dw wrap_verse: Versanfang
%define ST_WV_LEN   0xe2        ; dw wrap_verse: Verslaenge
%define ST_WV_X     0xe4        ; dw wrap_verse: x
%define ST_WV_Y     0xe6        ; dw wrap_verse: y
%define ST_WV_CAP   0xe8        ; dw wrap_verse: Kapazitaet (Prozent)
%define ST_WV_MAX   0xea        ; db wrap_verse: max. Zeilen
%define ST_WV_DRAW  0xeb        ; db wrap_verse: 1=zeichnen
%define ST_TMP32    0xec        ; dd Arbeitsbereich (Entprellung)
%define ST_POS_LO   0xec        ; dw Dateiposition low (Alias, nie
%define ST_POS_HI   0xee        ; dw Dateiposition high, gleichzeitig)
%define ST_GLOBCHAP 0xf0        ; dw globales Kapitel 0..1188
%define ST_LOADTRANS 0xf2       ; db 0=Luther, 1=Elberfelder
%define ST_BODYFS   0xf3        ; db Berkeley-Punktgroesse Fliesstext
%define ST_LD_DEST  0xf4        ; dw load_trans: Zielpuffer
%define ST_FR_OFF   0xf6        ; dw file_read: Ziel-Offset
%define ST_FR_LEN   0xf8        ; dw file_read: Bytezahl
%define ST_FS_LO    0xfa        ; dw Daten-Offset low
%define ST_FS_HI    0xfc        ; dw Daten-Offset high
%define ST_NZ_SEG   0xfe        ; dw normalize_name: Quellsegment (0=CS)

G1_METHOD 0x0a01, app_open
G1_METHOD 0x0a03, app_close
G1_METHOD 0x0004, meta_attach
G1_METHOD 0x0049, view_exposed
G1_METHOD 0x0057, view_closed
G1_METHOD 0x007b, kbd_char
G1_METHOD 0x00c3, start_select
G1_METHOD 0x0b00, dummy_tick

; ---------------------------------------------------------------- Lebenszyklus
app_open:
 push es
 pop ds
 ; Eintrittsregister sichern (ObjCallSuperNoLock braucht AX=0A01h)
 push ax
 push cx
 push dx
 push bp
 push si
 push di
 cmp byte [ST_MAGIC],0xa5
 je .ready
 mov byte [ST_MAGIC],0xa5
 call init_state
.ready:
 pop di
 pop si
 pop bp
 pop dx
 pop cx
 pop ax
 mov di,PROCESS_CLASS
 KCALL 489                       ; ObjCallSuperNoLock
 retf

dummy_tick:
 retf

app_close:
 mov word [ST_WIN],0
 xor cx,cx                       ; kein eigener Zustandsblock zu sichern
 retf

meta_attach:
 mov di,PROCESS_CLASS
 KCALL 489
 retf

view_closed:
 mov word [ST_WIN],0
 mov di,PROCESS_CLASS
 KCALL 489
 retf

view_exposed:
 push es
 pop ds
 call refresh_segments
 mov [ST_WIN],cx                 ; CX = Fensterhandle
 mov di,cx
 KCALL 211                       ; GrCreateState -> DI
 mov [ST_GSTATE],di
 KCALL 446                       ; GrBeginUpdate
 call draw_all
 mov di,[ST_GSTATE]
 KCALL 447                       ; GrEndUpdate
 mov di,[ST_GSTATE]
 KCALL 212                       ; GrDestroyState
 retf

; Vollbild neu zeichnen (nur bei Expose/Bedienung, kein Tick)
redraw_full:
 push bx
 push cx
 push dx
 push si
 push di
 call refresh_segments
 cmp word [ST_WIN],0
 je .done
 mov di,[ST_WIN]
 KCALL 211                       ; GrCreateState -> DI
 mov [ST_GSTATE],di
 call draw_all
 mov di,[ST_GSTATE]
 KCALL 212                       ; GrDestroyState
.done:
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 ret

; Die MemAlloc-Bloecke werden in init_state gesperrt
; angefordert und nie entsperrt (kein MemUnlock).
; Ihre Segmente bleiben damit fuer die Lebensdauer der App
; gueltig; ein Auffrischen (Lock/Unlock-Paar mit Weiterverwenden
; des Segments) findet nicht mehr statt.
refresh_segments:
 ret

; Anfangszustand + Puffer + BIBEL.DAT-Kopf/Index laden
init_state:
 mov byte [ST_MODE],MODE_READ
 mov byte [ST_BOOK],42           ; Johannes
 mov byte [ST_CHAP],1
 mov byte [ST_TOPVERSE],1
 mov byte [ST_HILITE],0
 mov byte [ST_COLS],2
 mov byte [ST_INMODE],0
 mov byte [ST_INLEN],0
 mov byte [ST_DATOK],1
 mov byte [ST_FSIZE],12
 mov byte [ST_BODYFS],12
 mov word [ST_W],640
 mov word [ST_H],460
 mov byte [ST_SELBOOK],42
 mov word [ST_HANDLE],0
 mov byte [ST_PATHIDX],0xff
 mov byte [ST_LASTKEY],0
 xor ax,ax
 mov [ST_LASTKEY_CS],ax
 mov [ST_LASTKEY_CS+2],ax
 mov [ST_HITCOUNT],ax
 mov [ST_HITTOP],ax
 mov [ST_HITSEL],ax
 mov [ST_RAWL],ax
 mov [ST_RAWE],ax
 mov byte [ST_VERSECOUNT],0
 ; Puffer per MemAlloc: CL=80h (HF_FIXED), CH=C0h (HAF_LOCK +
 ; HAF_ZERO_INIT) - fest und gesperrt, Segment bleibt gueltig.
 ; Es wird NIE MemUnlock aufgerufen (frueher Lock/Unlock-Paar
 ; mit Weiterverwenden des Segments = Fehlerursache).
 mov ax,ALLOC_SIZE
 mov cx,0xc080
 KCALL 0                         ; MemAlloc -> AX=Segment, BX=Handle
 jc .mem_err
 mov [ST_BUFSEG],ax
 mov [ST_MEMHANDLE],bx
 mov ax,ALLOC2_SIZE
 mov cx,0xc080
 KCALL 0
 jc .mem_err
 mov [ST_BUFSEG2],ax
 mov [ST_MEMHANDLE2],bx
 call status_clear
 call input_clear
 ; BIBEL.DAT oeffnen und nur den Kopf pruefen. Kein Index-/
 ; Buchtabelle-Cache: Buchmetadaten stehen fest im Codesegment,
 ; Datensaetze werden einzeln positioniert und verifiziert.
 call open_bibel
 jc .done                        ; DATOK=1: Fehlermeldung im Fenster
 mov word [ST_FS_LO],0
 mov word [ST_FS_HI],0
 call file_pos_abs
 jc .corrupt
 mov ax,[ST_BUFSEG]
 mov [ST_FR_SEG],ax
 mov word [ST_FR_OFF],SCR_HDR
 mov word [ST_FR_LEN],16
 call file_read
 jc .corrupt
 push es
 mov es,[ST_BUFSEG]
 cmp word [es:SCR_HDR],0x4247    ; "GB"
 jne .bad_magic
 cmp word [es:SCR_HDR+2],0x4249  ; "IB"
 jne .bad_magic
 cmp byte [es:SCR_HDR+4],2       ; Version 2 (Datensatzkoepfe+CRC)
 jne .bad_magic
 cmp byte [es:SCR_HDR+5],66      ; Buecher
 jne .bad_magic
 cmp word [es:SCR_HDR+6],1189    ; Kapitel gesamt
 jne .bad_magic
 cmp word [es:SCR_HDR+8],214     ; Index-Offset (16+66*3)
 jne .bad_magic
 cmp word [es:SCR_HDR+10],0
 jne .bad_magic
 cmp word [es:SCR_HDR+12],19238  ; Daten-Offset (214+1189*16)
 jne .bad_magic
 cmp word [es:SCR_HDR+14],0
 jne .bad_magic
 pop es
 mov word [ST_TOTALCH],1189
 mov byte [ST_DATOK],0
 mov byte [ST_LD_BOOK],42        ; Johannes 1
 mov byte [ST_LD_CHAP],1
 call load_current_chapter       ; verifiziert + transaktional
 ret
.bad_magic:
 pop es
.corrupt:
 mov byte [ST_DATOK],3
 call close_bibel_real
.done:
 ret
.mem_err:
 mov byte [ST_DATOK],2
 ret

; BIBEL.DAT oeffnen ueber DOS INT 21h AH=3Dh, absolute Pfade
; zuerst (DOCUMENT\BIBEL vor WORLD), bekannter Pfad wird direkt
; wiederverwendet. GEOS FileOpen/FileRead/FilePos sind hier nicht
; brauchbar: FileOpen erzeugte auf Johannes' System einen
; Systemdialog, FileRead/FilePos stuerzten bei grosser
; Dateiposition (Johannes 1, 3,97 MB) mit fataler Division
; durch 0 im Kernel ab. DOS-Lesen ist dagegen bewiesen.
; Erfolg: CF=0, ST_HANDLE/ST_PATHIDX gesetzt, Position 0.
open_bibel:
 cmp word [ST_HANDLE],0
 jne .already_open
 push bx
 push cx
 push dx
 push si
 cmp byte [ST_PATHIDX],0xff
 je .full_search
 xor bh,bh
 mov bl,[ST_PATHIDX]
 add bx,bx
 mov si,bx
 mov dx,[cs:path_table+si]
 call .try_open
 jnc .opened
 mov byte [ST_PATHIDX],0xff
.full_search:
 xor si,si
.loop:
 mov dx,[cs:path_table+si]
 test dx,dx
 jz .fail
 push si
 call .try_open
 pop si
 jnc .opened_idx
 add si,2
 jmp .loop
.opened_idx:
 push ax
 mov ax,si
 shr ax,1
 mov [ST_PATHIDX],al
 pop ax
.opened:
 mov [ST_HANDLE],ax
 mov word [ST_POS_LO],0
 mov word [ST_POS_HI],0
 clc
 jmp .out
.fail:
 stc
.out:
 pop si
 pop dx
 pop cx
 pop bx
 ret
.already_open:
 clc
 ret
; DX = Pfad im Codesegment -> AX=Handle, CF=Fehler
.try_open:
 push ds
 push cs
 pop ds
 mov ax,0x3d00                   ; DOS oeffnen, nur lesen
 int 0x21
 pop ds
 ret

close_bibel:
 ret                             ; Handle bleibt offen

; Datei wirklich schliessen (DOS AH=3Eh).
close_bibel_real:
 push ax
 push bx
 mov bx,[ST_HANDLE]
 test bx,bx
 jz .done
 mov ah,0x3e
 int 0x21
 mov word [ST_HANDLE],0
.done:
 pop bx
 pop ax
 ret

; Absolut positionieren auf ST_FS_HI:ST_FS_LO, OHNE FilePos:
; GEOS FilePos stuerzte bei grossem Offset (Johannes 1, 3,97 MB)
; mit fataler Division durch 0 im Kernel ab, DOS-Seek landete
; auf Johannes' System an falscher Position. Daher nur durch
; Vorwaerts-Lesen ueberspringen; Rueckwaertsziel oeffnet die
; Datei ueber den gemerkten Pfad neu (Position 0). Die aktuelle
; Position steht im DGROUP (ST_POS_LO/HI), nicht in einem
; beweglichen Puffer, und wird von file_read fortgeschrieben.
; CF=1 bei Oeffnen-/Lesefehler (z. B. Datei zu kurz).
file_pos_abs:
 push bx
 push cx
 push dx
 mov ax,[ST_POS_HI]
 cmp ax,[ST_FS_HI]
 ja .backward
 jb .forward
 mov ax,[ST_POS_LO]
 cmp ax,[ST_FS_LO]
 ja .backward
.forward:
 ; Differenz Ziel-Position durch Lesen ueberspringen
 mov ax,[ST_FS_LO]
 sub ax,[ST_POS_LO]
 mov bx,ax                       ; BX = Differenz low
 mov ax,[ST_FS_HI]
 sbb ax,[ST_POS_HI]
 mov cx,ax                       ; CX = Differenz high
.skip_loop:
 mov ax,cx
 or ax,bx
 jz .done
 mov ax,8192
 test cx,cx
 jnz .chunk
 cmp bx,8192
 jae .chunk
 mov ax,bx
.chunk:
 push bx
 push cx
 push ax
 mov [ST_FR_LEN],ax
 mov ax,[ST_BUFSEG]
 mov [ST_FR_SEG],ax
 mov word [ST_FR_OFF],BUF_COMP
 call file_read                  ; schreibt Position fort
 pop ax
 pop cx
 pop bx
 jc .err
 sub bx,ax
 sbb cx,0
 jmp .skip_loop
.backward:
 push word [ST_FS_HI]
 push word [ST_FS_LO]
 call close_bibel_real
 call open_bibel                 ; Position 0, gemerkter Pfad
 pop word [ST_FS_LO]
 pop word [ST_FS_HI]
 jc .err
 jmp .forward
.done:
 clc
 jmp .out
.err:
 stc
.out:
 pop dx
 pop cx
 pop bx
 ret

; AX Byte vorwaerts ueberspringen durch Lesen (kein FilePos,
; s. file_pos_abs). Der naechste Datensatzkopf wird danach
; verifiziert, eine falsche Position faellt also auf.
file_skip:
 push bx
 push cx
 mov bx,ax
.loop:
 test bx,bx
 jz .done
 mov ax,8192
 cmp bx,8192
 jae .chunk
 mov ax,bx
.chunk:
 push bx
 push ax
 mov [ST_FR_LEN],ax
 mov ax,[ST_BUFSEG]
 mov [ST_FR_SEG],ax
 mov word [ST_FR_OFF],BUF_COMP
 call file_read
 pop ax
 pop bx
 jc .err
 sub bx,ax
 jmp .loop
.done:
 clc
 jmp .out
.err:
 stc
.out:
 pop cx
 pop bx
 ret

; Genau ST_FR_LEN Byte nach ST_FR_SEG:ST_FR_OFF lesen (DOS
; AH=3Fh, AX=tatsaechlich gelesen). Gelesen wird, bis die
; Sollzahl erreicht ist oder nichts mehr kommt. Position
; ST_POS_LO/HI wird fortgeschrieben. CF=1 bei Fehler/kurzer Datei.
file_read:
 push bp
 mov bp,sp
 sub sp,2                        ; [bp-2]=gelesen gesamt
 push bx
 push cx
 push dx
 push si
 push di
 mov word [bp-2],0
.loop:
 mov cx,[ST_FR_LEN]
 sub cx,[bp-2]
 jz .done_ok
 mov bx,[ST_HANDLE]
 test bx,bx
 jz .done_err
 mov dx,[ST_FR_OFF]
 add dx,[bp-2]
 push ds
 mov ds,[ST_FR_SEG]
 mov ah,0x3f                     ; DOS lesen DS:DX, CX=Bytezahl
 int 0x21
 pop ds
 jc .done_err
 test ax,ax
 jz .done_err                    ; EOF ohne Fortschritt
 cmp ax,cx
 ja .done_err                    ; unbrauchbare Rueckgabe
 add [bp-2],ax
 jmp .loop
.done_ok:
 mov ax,[ST_FR_LEN]
 add [ST_POS_LO],ax
 adc word [ST_POS_HI],0
 mov byte [ST_T1],1
 jmp .out
.done_err:
 xor ax,ax
 mov byte [ST_T1],0
.out:
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,2                        ; wuerde CF loeschen, daher ST_T1
 pop bp
 cmp byte [ST_T1],0
 je .ret_err
 clc
 ret
.ret_err:
 stc
 ret

; Kapitelzahl von Buch AL -> AL (statische Tabelle im Codesegment,
; unabhaengig von BIBEL.DAT und jedem Puffer)
book_chapters:
 push bx
 xor ah,ah
 mov bx,ax
 add ax,bx
 add ax,bx                       ; AX = Buch*3
 mov bx,ax
 mov al,[cs:book_meta+bx]
 pop bx
 ret

; Erstes globales Kapitel von Buch AL -> AX (Codesegment)
book_first:
 push bx
 xor ah,ah
 mov bx,ax
 add ax,bx
 add ax,bx
 mov bx,ax
 mov ax,[cs:book_meta+bx+1]
 pop bx
 ret

; Globales Kapitel aus ST_LD_BOOK/ST_LD_CHAP -> ST_GLOBCHAP
compute_globchap:
 mov al,[ST_LD_BOOK]
 call book_first
 xor bh,bh
 mov bl,[ST_LD_CHAP]
 dec bx
 add ax,bx
 mov [ST_GLOBCHAP],ax
 ret

; Indexeintrag frisch aus der Datei lesen (kein Cache):
; ST_GLOBCHAP/ST_LOADTRANS -> Datensatz-Offset ST_FS_HI:ST_FS_LO,
; komprimierte Laenge ST_T7, Rohlaenge ST_T8. CF=Fehler.
read_index_entry:
 push ax
 push bx
 mov ax,[ST_GLOBCHAP]
 add ax,ax
 xor bh,bh
 mov bl,[ST_LOADTRANS]
 add ax,bx
 mov cl,3
 shl ax,cl                       ; (glob*2+trans)*8
 add ax,214                      ; Index-Offset
 mov [ST_FS_LO],ax
 mov word [ST_FS_HI],0
 call file_pos_abs
 jc .err
 mov ax,[ST_BUFSEG]
 mov [ST_FR_SEG],ax
 mov word [ST_FR_OFF],SCR_IDX
 mov word [ST_FR_LEN],8
 call file_read
 jc .err
 push es
 mov es,[ST_BUFSEG]
 mov ax,[es:SCR_IDX]
 mov [ST_FS_LO],ax
 mov ax,[es:SCR_IDX+2]
 mov [ST_FS_HI],ax
 mov ax,[es:SCR_IDX+4]
 mov [ST_T7],ax
 mov ax,[es:SCR_IDX+6]
 mov [ST_T8],ax
 pop es
 cmp word [ST_T7],0
 je .err
 cmp word [ST_T7],8192
 ja .err
 cmp word [ST_T8],0
 je .err
 cmp word [ST_T8],16384
 ja .err
 clc
 jmp .out
.err:
 stc
.out:
 pop bx
 pop ax
 ret

; Datensatzkopf an aktueller Dateiposition lesen und gegen die
; Erwartung pruefen: ST_LD_BOOK/ST_LD_CHAP/ST_LOADTRANS muessen
; mit Buch/Kapitel/Uebersetzung im Kopf uebereinstimmen.
; Setzt ST_T7/ST_T8 (Laengen aus dem Kopf). CF=Fehler/Abweichung.
read_record_header:
 push es
 mov ax,[ST_BUFSEG]
 mov [ST_FR_SEG],ax
 mov word [ST_FR_OFF],SCR_HDR
 mov word [ST_FR_LEN],16
 call file_read
 jc .err
 mov es,[ST_BUFSEG]
 cmp word [es:SCR_HDR],0x5247    ; "GR"
 jne .err
 cmp byte [es:SCR_HDR+2],2       ; Version
 jne .err
 mov al,[ST_LOADTRANS]
 cmp [es:SCR_HDR+3],al
 jne .err
 mov al,[ST_LD_BOOK]
 cmp [es:SCR_HDR+4],al
 jne .err
 mov al,[ST_LD_CHAP]
 cmp [es:SCR_HDR+5],al
 jne .err
 cmp byte [es:SCR_HDR+6],0       ; Verszahl
 je .err
 mov ax,[es:SCR_HDR+8]
 mov [ST_T7],ax
 mov ax,[es:SCR_HDR+10]
 mov [ST_T8],ax
 pop es
 cmp word [ST_T7],0
 je .err2
 cmp word [ST_T7],8192
 ja .err2
 cmp word [ST_T8],0
 je .err2
 cmp word [ST_T8],16384
 ja .err2
 clc
 ret
.err:
 pop es
.err2:
 stc
 ret

; Datensatz an aktueller Position (Kopf schon gelesen/geprueft)
; laden: komprimierte Daten lesen, entpacken nach ST_LD_DEST,
; CRC16, Verszahl und Zeichensatz verifizieren.
; AX=Rohlaenge, CF=Fehler. Falscher/Salat-Text kommt nie durch.
finish_record:
 push bx
 push cx
 push dx
 push si
 push di
 mov ax,[ST_BUFSEG]
 mov [ST_FR_SEG],ax
 mov word [ST_FR_OFF],BUF_COMP
 mov ax,[ST_T7]
 mov [ST_FR_LEN],ax
 call file_read
 jc .err
 mov si,BUF_COMP
 mov di,[ST_LD_DEST]
 mov cx,[ST_T7]
 mov dx,[ST_T8]
 call lz77_decompress
 jc .err
 mov si,[ST_LD_DEST]
 mov cx,[ST_T8]
 call crc16_buf
 push es
 mov es,[ST_BUFSEG]
 cmp ax,[es:SCR_HDR+12]          ; CRC16 des Rohtexts
 pop es
 jne .err
 mov si,[ST_LD_DEST]
 mov cx,[ST_T8]
 call count_verses
 push es
 mov es,[ST_BUFSEG]
 xor bh,bh
 mov bl,[es:SCR_HDR+6]           ; Verszahl aus dem Kopf
 pop es
 cmp ax,bx
 jne .err
 mov si,[ST_LD_DEST]
 mov cx,[ST_T8]
 call validate_text
 jc .err
 mov ax,[ST_T8]
 clc
 jmp .out
.err:
 xor ax,ax
 stc
.out:
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 ret

; Einen Datensatz (ST_LD_BOOK/ST_LD_CHAP/ST_LOADTRANS) ueber den
; Index positionieren, Kopf gegen Index und Erwartung pruefen,
; dann finish_record. AX=Rohlaenge, CF=Fehler.
load_record:
 push bx
 push cx
 call compute_globchap
 call read_index_entry
 jc .err
 push word [ST_T7]               ; Index-Laengen merken
 push word [ST_T8]
 call file_pos_abs               ; auf Datensatzkopf
 jc .err_pop
 call read_record_header         ; setzt T7/T8 aus dem Kopf
 jc .err_pop
 pop ax
 cmp ax,[ST_T8]
 jne .err_pop1
 pop ax
 cmp ax,[ST_T7]
 jne .err
 call finish_record
 jmp .out
.err_pop:
 add sp,4
 jmp .err
.err_pop1:
 add sp,2
.err:
 xor ax,ax
 stc
.out:
 pop cx
 pop bx
 ret

; CRC16-CCITT ueber SI/CX im Puffer -> AX
crc16_buf:
 push bx
 push cx
 push dx
 push si
 push es
 mov es,[ST_BUFSEG]
 mov ax,0xffff
 test cx,cx
 jz .done
.byte_loop:
 mov dh,[es:si]
 inc si
 xor ah,dh
 push cx
 mov cx,8
.bit_loop:
 shl ax,1
 jnc .no_poly
 xor ax,0x1021
.no_poly:
 loop .bit_loop
 pop cx
 loop .byte_loop
.done:
 pop es
 pop si
 pop dx
 pop cx
 pop bx
 ret

; LZ77 entpacken: SI=Quelle, DI=Ziel (beide im Puffer), CX=komp. Laenge,
; DX=Rohlaenge. Steuerbyte <128: Literalfolge Laenge+1. >=128: Match
; Laenge (b&0Fh)+3, Offset (((b>>4)&7)<<8|naechstes Byte)+1.
; CF=1, wenn der Strom nicht exakt die Rohlaenge ergibt oder ein
; Match vor den Zielanfang zeigt (falsche Dateiposition/Beschädigung
; darf nicht als Buchstabensalat angezeigt werden).
lz77_decompress:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 mov es,[ST_BUFSEG]
 mov ax,di
 add ax,dx
 push ax                         ; [bp-16] Zielende
 add cx,si
 push cx                         ; [bp-18] Quellenende
.loop:
 cmp di,[bp-16]
 jae .done_ok
 cmp si,[bp-18]
 jae .err                        ; Quelle leer, Ziel nicht voll
 mov al,[es:si]
 inc si
 cmp al,128
 jae .match
 ; Literalfolge
 xor ah,ah
 inc ax                          ; Laenge 1..128
 mov cx,ax
 mov bx,[bp-16]
 sub bx,di
 cmp cx,bx
 ja .err                         ; Literal ueber Zielende
 mov bx,[bp-18]
 sub bx,si
 cmp cx,bx
 ja .err                         ; Literal ueber Quellenende
.lit:
 mov al,[es:si]
 inc si
 mov [es:di],al
 inc di
 loop .lit
 jmp .loop
.match:
 cmp si,[bp-18]
 jae .err                        ; zweites Match-Byte fehlt
 mov ah,al
 and al,0x0f
 xor bh,bh
 mov bl,al
 add bx,3                        ; BX = Match-Laenge
 mov al,ah
 shr al,1
 shr al,1
 shr al,1
 shr al,1
 and al,7                        ; Offset-Highbits
 mov ah,al
 mov al,[es:si]
 inc si
 inc ax                          ; AX = Offset 1..2048
 mov cx,di
 sub cx,ax
 jc .err                         ; Quelle vor Pufferanfang
 push ax
 mov ax,[bp-16]
 sub ax,[bp-8]                   ; Zielanfang
 cmp cx,ax
 pop ax
 jb .err                         ; Match vor Zielanfang
 mov cx,[bp-16]
 sub cx,di
 cmp bx,cx
 ja .err                         ; Match ueber Zielende
 push si
 mov si,di
 sub si,ax                       ; Quelle im Zielpuffer
 mov cx,bx
.mcopy:
 mov al,[es:si]
 inc si
 mov [es:di],al
 inc di
 loop .mcopy
 pop si
 jmp .loop
.done_ok:
 add sp,4
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 clc
 ret
.err:
 add sp,4
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 stc
 ret

; Entpackten Kapiteltext pruefen: SI=Anfang, CX=Laenge.
; Nur druckbare ASCII-Zeichen, GEOS-Umlaute (80/85/86/8A/9A/9F/A7)
; und typografische Anfuehrungszeichen (D2..D5) plus 0Ah als
; Versende. Alles andere = falsche Position/Beschaedigung.
validate_text:
 push bx
 push cx
 push si
 push es
 test cx,cx
 jz .err
 mov es,[ST_BUFSEG]
 mov bx,si
 add bx,cx
 cmp byte [es:bx-1],0x0a
 jne .err
 xor bx,bx                       ; BX = Verszahl
.loop:
 mov al,[es:si]
 cmp al,0x0a
 je .newline
 cmp al,32
 jb .err
 cmp al,126
 jbe .next
 cmp al,0x80
 je .next
 cmp al,0x85
 je .next
 cmp al,0x86
 je .next
 cmp al,0x8a
 je .next
 cmp al,0x9a
 je .next
 cmp al,0x9f
 je .next
 cmp al,0xa7
 je .next
 cmp al,0xd2
 jb .err
 cmp al,0xd5
 ja .err
 jmp .next
.newline:
 inc bx
.next:
 inc si
 loop .loop
 test bx,bx
 jz .err
 clc
 jmp .out
.err:
 stc
.out:
 pop es
 pop si
 pop cx
 pop bx
 ret

; Beide Uebersetzungen des Zielkapitels (ST_LD_BOOK/ST_LD_CHAP)
; laden und verifizieren. Setzt ST_RAWL/ST_RAWE/ST_VERSECOUNT
; nur bei Erfolg. CF=Fehler (Pufferinhalt dann ungueltig).
load_both:
 push bx
 push cx
 mov byte [ST_LOADTRANS],0
 mov word [ST_LD_DEST],BUF_L
 call load_record
 jc .err
 push ax                         ; Rohlaenge Luther
 mov byte [ST_LOADTRANS],1
 mov word [ST_LD_DEST],BUF_E
 ; Elberfelder-Datensatz folgt direkt auf Luther: sequentiell
 ; lesen (Kopf wird verifiziert), sonst ueber Index als Rueckfall
 call read_record_header
 jc .elb_index
 call finish_record
 jnc .elb_done
.elb_index:
 call load_record
 jc .err_pop
.elb_done:
 mov [ST_RAWE],ax
 pop ax
 mov [ST_RAWL],ax
 mov si,BUF_L
 mov cx,[ST_RAWL]
 call count_verses
 mov [ST_T1],ax
 mov si,BUF_E
 mov cx,[ST_RAWE]
 call count_verses
 cmp ax,[ST_T1]
 jae .max_ok
 mov ax,[ST_T1]
.max_ok:
 mov [ST_VERSECOUNT],al
 clc
 jmp .out
.err_pop:
 add sp,2
.err:
 stc
.out:
 pop cx
 pop bx
 ret

; Zielkapitel (ST_LD_BOOK/ST_LD_CHAP) transaktional laden:
; Kopfzeile (ST_BOOK/ST_CHAP) wird erst nach verifiziertem Laden
; beider Spalten umgestellt. Bei Fehler ein Neuversuch mit
; frisch geoeffneter Datei; danach wird das bisherige Kapitel
; wieder geladen (oder der Text geleert) und eine klare Meldung
; gesetzt - nie falscher Text unter falscher Kopfzeile.
; Rueckgabe CF=1, wenn das Zielkapitel nicht geladen wurde.
load_current_chapter:
 cmp byte [ST_DATOK],0
 jne .dat_err
 push bp
 mov bp,sp
 push bx
 push cx
 xor bh,bh
 mov bl,[ST_BOOK]
 push bx                         ; [bp-6] bisheriges Buch
 mov bl,[ST_CHAP]
 push bx                         ; [bp-8] bisheriges Kapitel
 call load_both
 jnc .commit
 ; Neuversuch mit frisch geoeffneter Datei
 call close_bibel_real
 call open_bibel
 jc .restore
 call load_both
 jnc .commit
.restore:
 ; Bisheriges Kapitel wiederherstellen
 mov bx,[bp-8]                   ; bisheriges Kapitel
 mov [ST_LD_CHAP],bl
 mov bx,[bp-6]                   ; bisheriges Buch
 mov [ST_LD_BOOK],bl
 call load_both
 jnc .restored
 mov word [ST_RAWL],0
 mov word [ST_RAWE],0
 mov byte [ST_VERSECOUNT],0
.restored:
 pop bx
 pop bx
 mov si,str_err_load
 call set_status
 mov byte [ST_STATUSCOL],COL_RED
 pop cx
 pop bx
 pop bp
 stc
 ret
.commit:
 pop bx
 pop bx
 mov al,[ST_LD_BOOK]
 mov [ST_BOOK],al
 mov al,[ST_LD_CHAP]
 mov [ST_CHAP],al
 cmp byte [ST_TOPVERSE],1
 jae .top_lo_ok
 mov byte [ST_TOPVERSE],1
.top_lo_ok:
 mov al,[ST_VERSECOUNT]
 test al,al
 jz .ok
 cmp [ST_TOPVERSE],al
 jbe .ok
 mov [ST_TOPVERSE],al
.ok:
 pop cx
 pop bx
 pop bp
 clc
 ret
.dat_err:
 stc
 ret

; Verse zaehlen: SI=Puffer-Offset, CX=Laenge -> AX
count_verses:
 push bx
 push cx
 push si
 push es
 mov es,[ST_BUFSEG]
 xor bx,bx
 test cx,cx
 jz .done
.loop:
 cmp byte [es:si],0x0a
 jne .next
 inc bx
.next:
 inc si
 loop .loop
.done:
 mov ax,bx
 pop es
 pop si
 pop cx
 pop bx
 ret

; Vers suchen: AL=Versnummer (1..), AH=0 Luther / 1 Elberfelder.
; Rueckgabe SI=Anfang im Puffer, CX=Laenge ohne 0x0A (0 wenn fehlt).
verse_ptr:
 push bx
 push dx
 push es
 mov es,[ST_BUFSEG]
 mov si,BUF_L
 mov dx,[ST_RAWL]
 test ah,ah
 jz .have_buf
 mov si,BUF_E
 mov dx,[ST_RAWE]
.have_buf:
 add dx,si                       ; DX = Pufferende
 mov bl,1                        ; aktueller Vers
.scan:
 cmp bl,al
 je .found
 ; bis zum naechsten 0x0A
.skip:
 cmp si,dx
 jae .missing
 cmp byte [es:si],0x0a
 je .skip_done
 inc si
 jmp .skip
.skip_done:
 inc si
 inc bl
 jmp .scan
.found:
 xor cx,cx
.len:
 mov bx,si
 add bx,cx
 cmp bx,dx
 jae .done
 cmp byte [es:bx],0x0a
 je .done
 inc cx
 jmp .len
.missing:
 xor cx,cx
.done:
 pop es
 pop dx
 pop bx
 ret

; ---------------------------------------------------------------- Zeichenbasis
; Alle Zeichenroutinen: DS=DGROUP, BP/SI/DI bleiben erhalten (ausser
; dokumentierte Rueckgaben), AX/BX/CX/DX duerfen zerstoert werden.
set_color:                        ; AL = Palettenindex (Flaechenfarbe)
 push ax
 push bx
 push cx
 push dx
 push si
 push bp
 push di
 xor ah,ah
 mov di,[ST_GSTATE]
 KCALL 355                       ; GrSetAreaColor
 pop di
 pop bp
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 ret

fill_rect:                        ; AX=x BX=y CX=Breite DX=Hoehe, Farbe gesetzt
 push bp
 push si
 push di
 add cx,ax
 add dx,bx
 mov di,[ST_GSTATE]
 KCALL 336                       ; GrFillRect
 pop di
 pop si
 pop bp
 ret

draw_frame:                       ; AX=x BX=y CX=Breite DX=Hoehe, Farbe gesetzt
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 mov cx,[bp-6]
 mov dx,1
 call fill_rect
 mov ax,[bp-2]
 mov bx,[bp-4]
 add bx,[bp-8]
 dec bx
 mov cx,[bp-6]
 mov dx,1
 call fill_rect
 mov ax,[bp-2]
 mov bx,[bp-4]
 mov cx,1
 mov dx,[bp-8]
 call fill_rect
 mov ax,[bp-2]
 add ax,[bp-6]
 dec ax
 mov bx,[bp-4]
 mov cx,1
 mov dx,[bp-8]
 call fill_rect
 add sp,8
 pop bp
 ret

; ------------------------------------------------------- Systemschrift Berkeley
; ST_TX/ST_TY = linke obere Ecke der Textzeile, ST_TCOL = Farbe,
; ST_FSIZE = Punktgroesse. GrDrawText bekommt TY unveraendert
; (y = Oberkante der Glyphen, in den anderen Apps geprueft).
set_text_font:
 push ax
 push cx
 push dx
 push di
 mov di,[ST_GSTATE]
 mov cx,FONT_BERKELEY
 xor dh,dh
 mov dl,[ST_FSIZE]
 xor ah,ah
 KCALL 366                       ; GrSetFont
 xor ah,ah
 mov al,[ST_TCOL]
 mov di,[ST_GSTATE]
 KCALL 359                       ; GrSetTextColor
 pop di
 pop dx
 pop cx
 pop ax
 ret

; Zeichenbreite in Prozent der Punktgroesse (Serifenschrift-Schaetzung,
; Gross-/Kleinbuchstaben, Umlaute, Ziffern, Satzzeichen).
char_width_pct:                   ; AL = Zeichen -> AX = Prozent
 push bx
 cmp al,'A'
 jb .not_caps
 cmp al,'Z'
 ja .not_caps
 sub al,'A'
 xor bh,bh
 mov bl,al
 mov al,[cs:width_caps+bx]
 xor ah,ah
 pop bx
 ret
.not_caps:
 cmp al,'a'
 jb .not_lower
 cmp al,'z'
 ja .not_lower
 sub al,'a'
 xor bh,bh
 mov bl,al
 mov al,[cs:width_lower+bx]
 xor ah,ah
 pop bx
 ret
.not_lower:
 cmp al,'0'
 jb .punct
 cmp al,'9'
 ja .punct
 mov ax,50
 pop bx
 ret
.punct:
 cmp al,' '
 je .w25
 cmp al,'.'
 je .w25
 cmp al,','
 je .w25
 cmp al,':'
 je .w28
 cmp al,';'
 je .w28
 cmp al,'/'
 je .w28
 cmp al,'-'
 je .w33
 cmp al,'!'
 je .w33
 cmp al,'?'
 je .w44
 cmp al,'('
 je .w33
 cmp al,')'
 je .w33
 cmp al,'+'
 je .w56
 cmp al,'<'
 je .w56
 cmp al,'>'
 je .w56
 cmp al,'='
 je .w56
 cmp al,0x8a                     ; ae
 je .w56
 cmp al,0x9a                     ; oe
 je .w56
 cmp al,0x9f                     ; ue
 je .w56
 cmp al,0x80                     ; Ae
 je .w67
 cmp al,0x85                     ; Oe
 je .w72
 cmp al,0x86                     ; Ue
 je .w72
 cmp al,0xa7                     ; sz
 je .w50
 mov ax,50
 pop bx
 ret
.w25:
 mov ax,25
 pop bx
 ret
.w28:
 mov ax,28
 pop bx
 ret
.w33:
 mov ax,33
 pop bx
 ret
.w44:
 mov ax,44
 pop bx
 ret
.w50:
 mov ax,50
 pop bx
 ret
.w56:
 mov ax,56
 pop bx
 ret
.w67:
 mov ax,67
 pop bx
 ret
.w72:
 mov ax,72
 pop bx
 ret

; Prozent-Summe -> Pixel: AX=Prozent -> AX=Pixel (inkl. 25% Korrektur,
; Berkeley ist deutlich breiter als die Schaetztabelle)
pct_to_px:
 push bx
 push cx
 push dx
 xor bh,bh
 mov bl,[ST_FSIZE]
 mul bx
 mov bx,100
 xor dx,dx
 div bx
 mov cx,ax
 mov bx,4
 xor dx,dx
 div bx
 add ax,cx
 pop dx
 pop cx
 pop bx
 ret

; Breite eines ASCIIZ-Textes im Codesegment: SI -> AX Pixel, SI bleibt
text_width_cs:
 push bx
 push cx
 push dx
 push si
 xor cx,cx
.loop:
 mov al,[cs:si]
 test al,al
 jz .done
 inc si
 push cx
 call char_width_pct
 pop cx
 add cx,ax
 jmp .loop
.done:
 mov ax,cx
 call pct_to_px
 pop si
 pop dx
 pop cx
 pop bx
 ret

; Breite eines Pufferausschnitts: SI=Offset, CX=Laenge -> AX Pixel
text_width_buf:
 push bx
 push cx
 push dx
 push si
 push es
 mov es,[ST_TXSEG]
 xor dx,dx                       ; Prozent-Summe in DX (CX=Zaehler)
 test cx,cx
 jz .done
.loop:
 mov al,[es:si]
 inc si
 push cx
 push dx
 call char_width_pct
 pop dx
 pop cx
 add dx,ax
 loop .loop
.done:
 mov ax,dx
 call pct_to_px
 pop es
 pop si
 pop dx
 pop cx
 pop bx
 ret

; ASCIIZ-Text im Codesegment zeichnen: SI, Cursor rueckt vor
text_str:
 push si
 push di
 call text_width_cs
 push ax
 call set_text_font
 mov bx,[ST_TY]
 mov ax,[ST_TX]
 xor cx,cx                       ; CX=0: NUL-terminiert
 mov di,[ST_GSTATE]
 push ds
 push cs
 pop ds
 KCALL 330                       ; GrDrawText
 pop ds
 pop ax
 add [ST_TX],ax
 pop di
 pop si
 ret

; Pufferausschnitt zeichnen: SI=Offset im Puffer, CX=Laenge (>0)
text_buf:
 push si
 push di
 push cx
 call text_width_buf
 push ax
 call set_text_font
 mov bx,[ST_TY]
 mov ax,[ST_TX]
 pop dx                          ; geschaetzte Breite
 pop cx                          ; Laenge
 push dx
 mov di,[ST_GSTATE]
 push ds
 mov ds,[ST_TXSEG]
 KCALL 330                       ; GrDrawText DS:SI, CX=Laenge
 pop ds
 pop ax
 add [ST_TX],ax
 pop di
 pop si
 ret

; ASCIIZ-Text im Puffer zeichnen: SI=Offset
text_bufz:
 push si
 push cx
 push es
 mov es,[ST_TXSEG]
 xor cx,cx
.len:
 mov bx,si
 add bx,cx
 cmp byte [es:bx],0
 je .have
 inc cx
 cmp cx,200
 jb .len
.have:
 pop es
 test cx,cx
 jz .empty
 call text_buf
.empty:
 pop cx
 pop si
 ret

text_char:                        ; AL = einzelnes Zeichen
 push bp
 mov bp,sp
 xor ah,ah
 push ax                         ; Zeichen + NUL auf dem Stack
 push si
 push di
 call char_width_pct
 call pct_to_px
 push ax
 call set_text_font
 mov bx,[ST_TY]
 mov ax,[ST_TX]
 xor cx,cx
 lea si,[bp-2]
 mov di,[ST_GSTATE]
 push ds
 push ss
 pop ds
 KCALL 330
 pop ds
 pop ax
 add [ST_TX],ax
 pop di
 pop si
 add sp,2
 pop bp
 ret

text_num:                         ; AX = Zahl dezimal ohne fuehrende Nullen
 push bx
 push cx
 push dx
 xor cx,cx
 mov bx,10
.div:
 xor dx,dx
 div bx
 push dx
 inc cx
 test ax,ax
 jnz .div
.out:
 pop ax
 add al,'0'
 push cx
 call text_char
 pop cx
 loop .out
 pop dx
 pop cx
 pop bx
 ret

; ---------------------------------------------------------------- Vers-Umbruch
; wrap_verse: Vers (ST_WV_PTR/ST_WV_LEN im Puffer) auf Zeilen mit
; Kapazitaet ST_WV_CAP (Prozent) umbrechen. ST_WV_DRAW=0: nur zaehlen,
; Rueckgabe AX=Zeilen. ST_WV_DRAW=1: ab ST_WV_X/ST_WV_Y zeichnen,
; hoechstens ST_WV_MAX Zeilen, Rueckgabe AX=gezeichnete Zeilen.
; Wortweiser Umbruch; zu lange Woerter werden zeichenweise getrennt.
wrap_verse:
 push bp
 mov bp,sp
 sub sp,24
 ; [bp-2]=i (Position), [bp-4]=Zeilen, [bp-6]=aktuelle Breite Prozent
 ; [bp-8]=Zeilenanfang, [bp-10]=Zeilenende (exklusiv)
 ; [bp-12]=Wortanfang, [bp-14]=Wortende, [bp-16]=Wortbreite
 ; [bp-18]=gezeichnete Zeilen, [bp-20]=Versende
 push bx
 push cx
 push dx
 push si
 push di
 push es
 mov es,[ST_BUFSEG]
 mov word [bp-2],0
 mov word [bp-4],1
 mov word [bp-6],0
 mov ax,[ST_WV_PTR]
 mov [bp-8],ax
 mov [bp-10],ax
 mov word [bp-18],0
 add ax,[ST_WV_LEN]
 mov [bp-20],ax
 cmp word [ST_WV_LEN],0
 jne .word_loop
 mov word [bp-4],1               ; leerer Vers = eine (leere) Zeile
 jmp .finish
.word_loop:
 ; Leerzeichen ueberspringen
 mov si,[ST_WV_PTR]
 add si,[bp-2]
 cmp si,[bp-20]
 jae .finish
 cmp byte [es:si],' '
 jne .word_start
 inc word [bp-2]
 jmp .word_loop
.word_start:
 mov ax,[ST_WV_PTR]
 add ax,[bp-2]
 mov [bp-12],ax                  ; Wortanfang
 mov word [bp-16],0
.scan_word:
 mov si,[ST_WV_PTR]
 add si,[bp-2]
 cmp si,[bp-20]
 jae .word_done
 mov al,[es:si]
 cmp al,' '
 je .word_done
 call char_width_pct
 add [bp-16],ax
 inc word [bp-2]
 jmp .scan_word
.word_done:
 mov ax,[ST_WV_PTR]
 add ax,[bp-2]
 mov [bp-14],ax                  ; Wortende
 ; Passt das Wort in die aktuelle Zeile?
 mov ax,[bp-6]
 test ax,ax
 jz .no_space
 add ax,25                       ; Leerzeichen
.no_space:
 add ax,[bp-16]
 cmp ax,[ST_WV_CAP]
 jbe .fits
 ; Umbruch: bisherige Zeile abschliessen (falls nicht leer)
 cmp word [bp-6],0
 je .long_word
 call wrap_emit_line
 inc word [bp-4]
 mov word [bp-6],0
 mov ax,[bp-12]
 mov [bp-8],ax
 mov [bp-10],ax
.long_word:
 ; Wort allein breiter als Zeile? Zeichenweise aufteilen.
 mov ax,[bp-16]
 cmp ax,[ST_WV_CAP]
 jbe .fits
 ; Teilstueck bis zur Kapazitaet zeichnen/zaehlen
 mov si,[bp-12]
 xor dx,dx                       ; Breite Teilstueck
.part_scan:
 cmp si,[bp-14]
 jae .part_done
 mov al,[es:si]
 call char_width_pct
 add dx,ax
 cmp dx,[ST_WV_CAP]
 ja .part_done
 inc si
 jmp .part_scan
.part_done:
 cmp si,[bp-12]
 ja .part_ok
 inc si                          ; mindestens ein Zeichen
.part_ok:
 mov [bp-8],si                   ; merken: Restanfang
 push si
 mov ax,[bp-12]
 mov [bp-8],ax                   ; Zeile = Teilstueck
 mov [bp-10],si
 call wrap_emit_line
 inc word [bp-4]
 pop si
 mov [bp-12],si
 ; Restbreite neu berechnen
 xor dx,dx
.rest_scan:
 cmp si,[bp-14]
 jae .rest_done
 mov al,[es:si]
 call char_width_pct
 add dx,ax
 inc si
 jmp .rest_scan
.rest_done:
 mov [bp-16],dx
 mov ax,[bp-12]
 mov [bp-8],ax
 mov [bp-10],ax
 mov word [bp-6],0
 jmp .long_word
.fits:
 cmp word [bp-6],0
 je .first_in_line
 add word [bp-6],25
 jmp .add_word
.first_in_line:
 mov ax,[bp-12]
 mov [bp-8],ax
.add_word:
 mov ax,[bp-16]
 add [bp-6],ax
 mov ax,[bp-14]
 mov [bp-10],ax
 jmp .word_loop
.finish:
 ; Letzte Zeile
 cmp byte [ST_WV_DRAW],0
 je .count_only
 cmp word [bp-6],0
 je .drawn
 call wrap_emit_line
.drawn:
 mov ax,[bp-18]
 jmp .out
.count_only:
 mov ax,[bp-4]
.out:
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,24
 pop bp
 ret

; Hilfsroutine zu wrap_verse (gleicher Stack-Rahmen BP):
; Zeile [bp-8]..[bp-10] zeichnen, wenn Zeichnen aktiv und Platz ist.
wrap_emit_line:
 cmp byte [ST_WV_DRAW],0
 je .done
 mov ax,[bp-18]
 xor bh,bh
 mov bl,[ST_WV_MAX]
 cmp ax,bx
 jae .done
 push si
 push cx
 push dx
 mov ax,[ST_WV_X]
 mov [ST_TX],ax
 mov ax,[bp-18]
 mov bx,[ST_LH]
 mul bx                          ; AX = Zeile * Zeilenhoehe
 add ax,[ST_WV_Y]
 mov [ST_TY],ax
 mov si,[bp-8]
 mov cx,[bp-10]
 sub cx,si
 jz .skip
 call text_buf
.skip:
 inc word [bp-18]
 pop dx
 pop cx
 pop si
.done:
 ret

%define ST_BODYFS 0xf3          ; db Text-Punktgroesse (Sicherung)
%define ST_BTNW   0xde          ; dw Schaltflaechenbreite (Geometrie)

; ---------------------------------------------------------------- Zeichnen
draw_all:
 mov ax,[ST_BUFSEG]
 mov [ST_TXSEG],ax
 push bp
 mov bp,sp
 sub sp,8
 mov di,[ST_GSTATE]
 KCALL 440                       ; GrGetWinBounds -> AX,BX,CX,DX
 sub cx,ax
 sub dx,bx
 cmp cx,200
 jb .fallback_w
 cmp cx,2048
 ja .fallback_w
 mov [ST_W],cx
 jmp .width_ok
.fallback_w:
 mov word [ST_W],640
.width_ok:
 cmp dx,160
 jb .fallback_h
 cmp dx,1536
 ja .fallback_h
 mov [ST_H],dx
 jmp .height_ok
.fallback_h:
 mov word [ST_H],460
.height_ok:
 ; Punktgroesse nach Fensterbreite
 mov byte [ST_BODYFS],11
 cmp word [ST_W],400
 jb .fs_done
 mov byte [ST_BODYFS],12
 cmp word [ST_W],520
 jb .fs_done
 mov byte [ST_BODYFS],14
 cmp word [ST_W],760
 jb .fs_done
 mov byte [ST_BODYFS],15
.fs_done:
 cmp word [ST_H],300
 jae .fs_ok
 cmp byte [ST_BODYFS],10
 jbe .fs_ok
 dec byte [ST_BODYFS]
.fs_ok:
 cmp byte [ST_BODYFS],9
 jae .bodyfs_lo_ok
 mov byte [ST_BODYFS],9
.bodyfs_lo_ok:
 cmp byte [ST_BODYFS],16
 jbe .bodyfs_hi_ok
 mov byte [ST_BODYFS],16
.bodyfs_hi_ok:
 mov al,[ST_BODYFS]
 mov [ST_FSIZE],al
 xor ah,ah
 add ax,5
 mov [ST_LH],ax                  ; Zeilenhoehe
 ; Hintergrund weiss, Rahmen dunkelgrau
 mov al,COL_WHITE
 call set_color
 xor ax,ax
 xor bx,bx
 mov cx,[ST_W]
 mov dx,[ST_H]
 call fill_rect
 mov al,COL_DGREY
 call set_color
 mov ax,2
 mov bx,2
 mov cx,[ST_W]
 sub cx,4
 mov dx,[ST_H]
 sub dx,4
 call draw_frame
 ; Geometrie Textbereich
 mov ax,[ST_BODYFS]
 xor ah,ah
 add ax,5                        ; Titelgroesse
 add ax,12
 mov [ST_TEXTY],ax               ; vorlaeufig: Spaltenkopf
 mov ax,[ST_H]
 sub ax,98
 mov [ST_TEXTBOT],ax
 cmp byte [ST_DATOK],0
 jne .error_screen
 call draw_title
 cmp byte [ST_MODE],MODE_BOOKS
 je .books
 cmp byte [ST_MODE],MODE_HITS
 je .hits
 cmp byte [ST_MODE],MODE_SEARCH
 je .search
 call draw_read
 jmp .bottom
.books:
 call draw_books
 jmp .bottom
.hits:
 call draw_hits
 jmp .bottom
.search:
 call draw_search
 jmp .out
.bottom:
 call draw_bottom
 jmp .out
.error_screen:
 call draw_error
.out:
 add sp,8
 pop bp
 ret

; Titelzeile: aktuelle Stelle bzw. Modus, rechts "GeoBibel"
draw_title:
 mov al,[ST_BODYFS]
 add al,5
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_RED
 mov word [ST_TX],10
 mov word [ST_TY],6
 cmp byte [ST_MODE],MODE_BOOKS
 je .books
 cmp byte [ST_MODE],MODE_HITS
 je .hits
 cmp byte [ST_MODE],MODE_SEARCH
 je .search
 ; Buchname + Kapitel
 xor bh,bh
 mov bl,[ST_BOOK]
 call book_name_ptr              ; SI = Name im Codesegment
 call text_str
 mov al,' '
 call text_char
 mov al,' '
 call text_char
 xor ah,ah
 mov al,[ST_CHAP]
 call text_num
 jmp .right
.books:
 mov si,str_books_title
 call text_str
 jmp .right
.hits:
 mov si,str_hits_title
 call text_str
 jmp .right
.search:
 mov si,str_search_title
 call text_str
.right:
 mov al,[ST_BODYFS]
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_DGREY
 mov si,str_geobibel
 call text_width_cs
 mov bx,[ST_W]
 sub bx,10
 sub bx,ax
 mov [ST_TX],bx
 mov word [ST_TY],10
 call text_str
 ret

; Buchname: BL=Buch -> SI=Zeiger auf Namensfeld (40-Byte-Satz)
book_name_ptr:
 push ax
 push bx
 xor bh,bh
 mov ax,bx
 mov bx,40
 mul bx
 mov si,ax
 add si,book_table
 pop bx
 pop ax
 ret

; Fehlermeldung statt Absturz
draw_error:
 mov al,[ST_BODYFS]
 add al,5
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_RED
 mov word [ST_TX],10
 mov word [ST_TY],10
 mov si,str_geobibel
 call text_str
 mov al,[ST_BODYFS]
 add al,2
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_BLACK
 mov word [ST_TX],10
 mov word [ST_TY],60
 cmp byte [ST_DATOK],2
 je .mem
 cmp byte [ST_DATOK],3
 je .corrupt
 mov si,str_err_dat1
 call text_str
 mov word [ST_TX],10
 mov word [ST_TY],90
 mov si,str_err_dat2
 call text_str
 mov word [ST_TX],10
 mov word [ST_TY],130
 mov si,str_err_dat3
 call text_str
 ret
.mem:
 mov si,str_err_mem
 call text_str
 ret
.corrupt:
 mov si,str_err_corrupt1
 call text_str
 mov word [ST_TX],10
 mov word [ST_TY],90
 mov si,str_err_corrupt2
 call text_str
 mov word [ST_TX],10
 mov word [ST_TY],130
 mov si,str_err_dat3
 call text_str
 ret

; Zweispaltige (oder einspaltige) Leseansicht, versweise synchron
draw_read:
 push bp
 mov bp,sp
 sub sp,20
 ; [bp-2]=y, [bp-4]=Vers, [bp-6]=Zeilen L, [bp-8]=Zeilen E,
 ; [bp-10]=Zeilen gesamt, [bp-12]=rechte Spalte x, [bp-14]=Kapazitaet
 ; [bp-16]=Zeilen zeichnen, [bp-18]=verfuegbare Zeilen
 ; Spaltenkopf
 mov al,[ST_BODYFS]
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_DGREY
 mov word [ST_TX],10
 mov ax,[ST_TEXTY]
 mov [ST_TY],ax
 mov si,str_luther
 call text_str
 ; Zweispaltig?
 mov byte [ST_TWOCOL],0
 cmp byte [ST_COLS],2
 jne .one_col
 cmp word [ST_W],480
 jb .one_col
 mov byte [ST_TWOCOL],1
.one_col:
 cmp byte [ST_TWOCOL],0
 je .colw_one
 mov ax,[ST_W]
 sub ax,38
 shr ax,1
 mov [ST_COLW],ax
 add ax,28
 mov [bp-12],ax                  ; rechte Spalte x = 10+colw+18
 mov word [ST_TX],0
 mov ax,[bp-12]
 mov [ST_TX],ax
 mov ax,[ST_TEXTY]
 mov [ST_TY],ax
 mov si,str_elberfelder
 call text_str
 jmp .colw_done
.colw_one:
 mov ax,[ST_W]
 sub ax,20
 mov [ST_COLW],ax
 mov word [bp-12],0
.colw_done:
 ; Textbereich unter Spaltenkopf
 mov ax,[ST_TEXTY]
 add ax,[ST_LH]
 add ax,4
 mov [bp-2],ax                   ; y
 ; Kapazitaet in Prozent: (colw-30)*68/Punktgroesse (Berkeley ist
 ; breiter als die Schaetztabelle, daher konservativ; mit 76 lief
 ; der Text im kleinen Fenster rechts aus dem Fenster). 32-bit:
 ; DX aus mul NICHT loeschen (maximiert einspaltig lief das Produkt
 ; ueber 16 bit und ergab eine schmale Textsaeule). Ergebnis
 ; klemmen, damit nie eine Saeule oder Ueberlauf entsteht.
 mov ax,[ST_COLW]
 sub ax,30
 jnc .cap_w_ok
 xor ax,ax
.cap_w_ok:
 mov bx,68
 mul bx                          ; DX:AX = (colw-30)*68
 xor bh,bh
 mov bl,[ST_BODYFS]
 div bx                          ; AX = Kapazitaet in Prozent
 cmp ax,900
 jae .cap_lo_ok
 mov ax,900
.cap_lo_ok:
 cmp ax,5200
 jbe .cap_hi_ok
 mov ax,5200
.cap_hi_ok:
 mov [bp-14],ax
 mov [ST_WV_CAP],ax
 ; Trennlinie
 cmp byte [ST_TWOCOL],0
 je .no_divider
 mov al,COL_GREY
 call set_color
 mov ax,[bp-12]
 sub ax,9
 mov bx,[bp-2]
 mov cx,1
 mov dx,[ST_TEXTBOT]
 sub dx,bx
 call fill_rect
.no_divider:
 xor ah,ah
 mov al,[ST_TOPVERSE]
 mov [bp-4],ax
 mov byte [ST_PAGEVERSES],0
 mov byte [ST_LASTPAGE],0
.verse_loop:
 mov ax,[bp-4]
 cmp al,[ST_VERSECOUNT]
 ja .done
 ; Zeilen Luther zaehlen
 mov al,[bp-4]
 xor ah,ah
 call verse_ptr
 mov [ST_WV_PTR],si
 mov [ST_WV_LEN],cx
 mov byte [ST_WV_DRAW],0
 call wrap_verse
 mov [bp-6],ax
 mov word [bp-8],1
 cmp byte [ST_TWOCOL],0
 je .lines_done
 mov al,[bp-4]
 mov ah,1
 call verse_ptr
 mov [ST_WV_PTR],si
 mov [ST_WV_LEN],cx
 mov byte [ST_WV_DRAW],0
 call wrap_verse
 mov [bp-8],ax
.lines_done:
 mov ax,[bp-6]
 cmp ax,[bp-8]
 jae .max_ok
 mov ax,[bp-8]
.max_ok:
 test ax,ax
 jnz .lines_ok
 mov ax,1
.lines_ok:
 mov [bp-10],ax
 ; Verfuegbare Zeilen
 mov ax,[ST_TEXTBOT]
 sub ax,[bp-2]
 xor dx,dx
 div word [ST_LH]
 mov [bp-18],ax
 test ax,ax
 jz .done
 mov ax,[bp-10]
 mov [bp-16],ax
 cmp ax,[bp-18]
 jbe .fits
 cmp byte [ST_PAGEVERSES],0
 jne .done                       ; Vers auf naechste Seite
 mov ax,[bp-18]                  ; sehr langer Vers: Teil zeichnen
 mov [bp-16],ax
.fits:
 ; Hervorhebung
 mov ax,[bp-4]
 cmp al,[ST_HILITE]
 jne .no_hilite
 mov al,COL_HILITE
 call set_color
 mov ax,6
 mov bx,[bp-2]
 dec bx
 mov cx,[ST_W]
 sub cx,12
 mov ax,[bp-16]
 mul word [ST_LH]
 mov dx,ax
 inc dx
 mov ax,6
 call fill_rect
.no_hilite:
 ; Versnummer + Text links
 mov al,[ST_BODYFS]
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_RED
 mov word [ST_TX],10
 mov ax,[bp-2]
 mov [ST_TY],ax
 mov ax,[bp-4]
 call text_num
 mov byte [ST_TCOL],COL_BLACK
 mov al,[bp-4]
 xor ah,ah
 call verse_ptr
 mov [ST_WV_PTR],si
 mov [ST_WV_LEN],cx
 mov word [ST_WV_X],40
 mov ax,[bp-2]
 mov [ST_WV_Y],ax
 mov ax,[bp-16]
 mov [ST_WV_MAX],al
 mov byte [ST_WV_DRAW],1
 call wrap_verse
 ; Rechte Spalte
 cmp byte [ST_TWOCOL],0
 je .verse_done
 mov byte [ST_TCOL],COL_RED
 mov ax,[bp-12]
 mov [ST_TX],ax
 mov ax,[bp-2]
 mov [ST_TY],ax
 mov ax,[bp-4]
 call text_num
 mov byte [ST_TCOL],COL_BLACK
 mov al,[bp-4]
 mov ah,1
 call verse_ptr
 mov [ST_WV_PTR],si
 mov [ST_WV_LEN],cx
 mov ax,[bp-12]
 add ax,30
 mov [ST_WV_X],ax
 mov ax,[bp-2]
 mov [ST_WV_Y],ax
 mov ax,[bp-16]
 mov [ST_WV_MAX],al
 mov byte [ST_WV_DRAW],1
 call wrap_verse
.verse_done:
 inc byte [ST_PAGEVERSES]
 mov ax,[bp-4]
 cmp al,[ST_VERSECOUNT]
 jne .not_last
 mov byte [ST_LASTPAGE],1
.not_last:
 mov ax,[bp-16]
 mul word [ST_LH]
 add ax,3                        ; Versabstand
 add [bp-2],ax
 inc word [bp-4]
 mov ax,[bp-2]
 add ax,[ST_LH]
 cmp ax,[ST_TEXTBOT]
 ja .done
 jmp .verse_loop
.done:
 add sp,20
 pop bp
 ret

; Buchliste: 3 Spalten a 22 Buecher
draw_books:
 push bp
 mov bp,sp
 sub sp,12
 ; [bp-2]=Buch, [bp-4]=Spaltenbreite, [bp-6]=Zeilenhoehe,
 ; [bp-8]=Spalte, [bp-10]=Zeile
 mov ax,[ST_W]
 sub ax,20
 mov bx,3
 xor dx,dx
 div bx
 mov [bp-4],ax
 mov ax,[ST_TEXTBOT]
 sub ax,[ST_TEXTY]
 mov bx,22
 xor dx,dx
 div bx
 mov [bp-6],ax
 mov byte [ST_FSIZE],12
 cmp word [bp-6],16
 jae .fs_ok
 mov byte [ST_FSIZE],10
 cmp word [bp-6],13
 jae .fs_ok
 mov byte [ST_FSIZE],9
.fs_ok:
 mov word [bp-2],0
.book_loop:
 cmp word [bp-2],66
 jae .done
 mov ax,[bp-2]
 mov bx,22
 xor dx,dx
 div bx                          ; AX=Spalte, DX=Zeile
 mov [bp-8],ax
 mov [bp-10],dx
 mov ax,[bp-2]
 cmp al,[ST_SELBOOK]
 jne .no_sel
 mov al,COL_GREY
 call set_color
 mov ax,[bp-8]
 mul word [bp-4]
 add ax,8
 push ax
 mov ax,[bp-10]
 mul word [bp-6]
 add ax,[ST_TEXTY]
 mov bx,ax
 pop ax
 mov cx,[bp-4]
 sub cx,4
 mov dx,[bp-6]
 call fill_rect
.no_sel:
 mov ax,[bp-8]
 mul word [bp-4]
 add ax,12
 mov [ST_TX],ax
 mov ax,[bp-10]
 mul word [bp-6]
 add ax,[ST_TEXTY]
 mov [ST_TY],ax
 mov byte [ST_TCOL],COL_BLACK
 mov ax,[bp-2]
 cmp al,[ST_BOOK]
 jne .name
 mov byte [ST_TCOL],COL_RED
.name:
 mov bx,[bp-2]
 call book_name_ptr
 call text_str
 inc word [bp-2]
 jmp .book_loop
.done:
 add sp,12
 pop bp
 ret

; Trefferliste
draw_hits:
 push bp
 mov bp,sp
 sub sp,12
 ; [bp-2]=Zeile, [bp-4]=Trefferindex, [bp-6]=Zeilen gesamt
 mov al,[ST_BODYFS]
 mov [ST_FSIZE],al
 mov ax,[ST_TEXTBOT]
 sub ax,[ST_TEXTY]
 xor dx,dx
 div word [ST_LH]
 mov [bp-6],ax
 mov word [bp-2],0
.row_loop:
 mov ax,[bp-2]
 cmp ax,[bp-6]
 jae .done
 mov ax,[ST_HITTOP]
 add ax,[bp-2]
 mov [bp-4],ax
 cmp ax,[ST_HITCOUNT]
 jae .done
 ; y
 mov ax,[bp-2]
 mul word [ST_LH]
 add ax,[ST_TEXTY]
 mov [ST_TY],ax
 ; Auswahl
 mov ax,[bp-4]
 cmp ax,[ST_HITSEL]
 jne .no_sel
 mov al,COL_HILITE
 call set_color
 mov ax,6
 mov bx,[ST_TY]
 dec bx
 mov cx,[ST_W]
 sub cx,12
 mov dx,[ST_LH]
 inc dx
 call fill_rect
.no_sel:
 ; Treffersatz im Puffer: Buch, Kapitel, Vers, 0, Textanfang (32)
 mov ax,[bp-4]
 mov bx,HIT_SIZE
 mul bx
 add ax,BUF_HITS
 mov [ST_T1],ax                  ; Satzzeiger
 mov word [ST_TX],10
 mov byte [ST_TCOL],COL_RED
 push es
 mov es,[ST_BUFSEG2]
 mov bx,[ST_T1]
 mov bl,[es:bx]
 pop es
 call book_name_ptr
 call text_str
 mov al,' '
 call text_char
 push es
 mov es,[ST_BUFSEG2]
 mov bx,[ST_T1]
 mov al,[es:bx+1]
 xor ah,ah
 pop es
 call text_num
 mov al,','
 call text_char
 push es
 mov es,[ST_BUFSEG2]
 mov bx,[ST_T1]
 mov al,[es:bx+2]
 xor ah,ah
 pop es
 call text_num
 mov byte [ST_TCOL],COL_BLACK
 mov al,' '
 call text_char
 mov al,' '
 call text_char
 mov si,[ST_T1]
 add si,4
 mov ax,[ST_BUFSEG2]
 mov [ST_TXSEG],ax
 call text_bufz
 mov ax,[ST_BUFSEG]
 mov [ST_TXSEG],ax
 inc word [bp-2]
 jmp .row_loop
.done:
 add sp,12
 pop bp
 ret

; Suchfortschritt
draw_search:
 mov al,[ST_BODYFS]
 add al,2
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_BLACK
 mov word [ST_TX],10
 mov ax,[ST_TEXTY]
 add ax,20
 mov [ST_TY],ax
 mov si,str_searching
 call text_str
 mov ax,[ST_SEARCHCHAP]
 call text_num
 mov si,str_of
 call text_str
 mov ax,[ST_TOTALCH]
 call text_num
 ; Balken
 mov al,COL_DGREY
 call set_color
 mov ax,10
 mov bx,[ST_TY]
 add bx,40
 mov cx,[ST_W]
 sub cx,20
 mov dx,18
 call draw_frame
 mov ax,[ST_SEARCHCHAP]
 mov bx,[ST_W]
 sub bx,24
 mul bx
 mov bx,[ST_TOTALCH]
 test bx,bx
 jz .done
 div bx                          ; DX:AX / Kapitel gesamt = Fuellbreite
 test ax,ax
 jz .done
 mov cx,ax
 mov al,COL_RED
 call set_color
 mov ax,12
 mov bx,[ST_TY]
 add bx,42
 mov dx,14
 call fill_rect
.done:
 ret

; Statuszeile, Eingabezeile, Schaltflaechen
draw_bottom:
 push bp
 mov bp,sp
 sub sp,8
 ; Status
 mov al,[ST_BODYFS]
 dec al
 cmp al,9
 jae .sfs_ok
 mov al,9
.sfs_ok:
 mov [ST_FSIZE],al
 mov al,[ST_STATUSCOL]
 mov [ST_TCOL],al
 mov word [ST_TX],10
 mov ax,[ST_H]
 sub ax,92
 mov [ST_TY],ax
 ; Status leer? Standard-Hinweis
 push es
 mov es,[ST_BUFSEG]
 cmp byte [es:SCR_STATUS],0
 pop es
 je .default_status
 mov si,SCR_STATUS
 call text_bufz
 jmp .input
.default_status:
 mov byte [ST_TCOL],COL_DGREY
 mov si,str_hint
 call text_str
.input:
 ; Eingabefeld
 mov al,COL_DGREY
 call set_color
 mov ax,10
 mov bx,[ST_H]
 sub bx,72
 mov cx,[ST_W]
 sub cx,20
 mov dx,26
 call draw_frame
 mov al,[ST_BODYFS]
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_RED
 mov word [ST_TX],16
 mov ax,[ST_H]
 sub ax,67
 mov [ST_TY],ax
 cmp byte [ST_INMODE],0
 jne .wort_label
 mov si,str_stelle_label
 call text_str
 jmp .input_text
.wort_label:
 mov si,str_wort_label
 call text_str
.input_text:
 mov byte [ST_TCOL],COL_BLACK
 mov si,SCR_INPUT
 call text_bufz
 mov al,'_'
 call text_char
 ; Schaltflaechen
 mov ax,[ST_W]
 sub ax,20
 sub ax,30                       ; 5 Abstaende a 6
 mov bx,6
 xor dx,dx
 div bx
 mov [ST_BTNW],ax
 mov word [bp-2],0               ; Knopfindex
.btn_loop:
 cmp word [bp-2],6
 jae .done
 ; x = 10 + i*(btnw+6)
 mov ax,[bp-2]
 mov bx,[ST_BTNW]
 add bx,6
 mul bx
 add ax,10
 mov [bp-4],ax
 ; Fuellung: aktiver Modus-Knopf gelb, sonst hellgrau
 mov al,COL_GREY
 cmp word [bp-2],3
 jne .check_wort
 cmp byte [ST_INMODE],0
 jne .fill
 mov al,COL_HILITE
 jmp .fill
.check_wort:
 cmp word [bp-2],4
 jne .fill
 cmp byte [ST_INMODE],1
 jne .fill
 mov al,COL_HILITE
.fill:
 call set_color
 mov ax,[bp-4]
 mov bx,[ST_H]
 sub bx,40
 mov cx,[ST_BTNW]
 mov dx,32
 call fill_rect
 mov al,COL_DGREY
 call set_color
 mov ax,[bp-4]
 mov bx,[ST_H]
 sub bx,40
 mov cx,[ST_BTNW]
 mov dx,32
 call draw_frame
 ; Beschriftung zentriert
 mov al,[ST_BODYFS]
 dec al
 cmp al,9
 jae .bfs_ok
 mov al,9
.bfs_ok:
 mov [ST_FSIZE],al
 mov byte [ST_TCOL],COL_BLACK
 mov bx,[bp-2]
 add bx,bx
 mov si,[cs:button_labels+bx]
 call text_width_cs
 mov bx,[ST_BTNW]
 sub bx,ax
 shr bx,1
 add bx,[bp-4]
 mov [ST_TX],bx
 mov ax,[ST_H]
 sub ax,32
 mov [ST_TY],ax
 mov bx,[bp-2]
 add bx,bx
 mov si,[cs:button_labels+bx]
 call text_str
 inc word [bp-2]
 jmp .btn_loop
.done:
 add sp,8
 pop bp
 ret

; ---------------------------------------------------------------- Status
; Status aus Codesegment-Text setzen: SI
set_status:
 push si
 push di
 push es
 mov es,[ST_BUFSEG]
 mov di,SCR_STATUS
.copy:
 cmp di,SCR_STATUS+95
 jae .term
 mov al,[cs:si]
 mov [es:di],al
 inc si
 inc di
 test al,al
 jnz .copy
 jmp .out
.term:
 mov byte [es:di],0
.out:
 pop es
 pop di
 pop si
 ret

status_clear:
 push es
 mov es,[ST_BUFSEG]
 mov byte [es:SCR_STATUS],0
 pop es
 mov byte [ST_STATUSCOL],COL_BLACK
 ret

; An Status anhaengen: SI = ASCIIZ im Codesegment
status_append_cs:
 push si
 push di
 push es
 mov es,[ST_BUFSEG]
 mov di,SCR_STATUS
.find_end:
 cmp di,SCR_STATUS+95
 jae .term
 cmp byte [es:di],0
 je .copy
 inc di
 jmp .find_end
.copy:
 cmp di,SCR_STATUS+95
 jae .term
 mov al,[cs:si]
 mov [es:di],al
 inc si
 inc di
 test al,al
 jnz .copy
 jmp .out
.term:
 mov byte [es:di],0
.out:
 pop es
 pop di
 pop si
 ret

; Zahl an Status anhaengen: AX
status_append_num:
 push bx
 push cx
 push dx
 push di
 push es
 mov es,[ST_BUFSEG]
 mov di,SCR_STATUS
.find_end:
 cmp di,SCR_STATUS+90
 jae .digits
 cmp byte [es:di],0
 je .digits
 inc di
 jmp .find_end
.digits:
 xor cx,cx
 mov bx,10
.div:
 xor dx,dx
 div bx
 push dx
 inc cx
 test ax,ax
 jnz .div
.out:
 pop ax
 add al,'0'
 mov [es:di],al
 inc di
 loop .out
 mov byte [es:di],0
 pop es
 pop di
 pop dx
 pop cx
 pop bx
 ret

; ---------------------------------------------------------------- Aktionen
goto_chapter:                     ; ST_LD_BOOK/ST_LD_CHAP = Ziel, AL=Vers (0=Anfang)
 push ax
 ; Bereichspruefung gegen die statische Buchtabelle: kein
 ; ungueltiges Buch/Kapitel laden oder anzeigen ("2. Mose 254").
 cmp byte [ST_LD_BOOK],66
 jae .invalid
 cmp byte [ST_LD_CHAP],1
 jb .invalid
 mov al,[ST_LD_BOOK]
 call book_chapters
 cmp [ST_LD_CHAP],al
 ja .invalid
 call status_clear
 call load_current_chapter       ; stellt Kopfzeile erst bei Erfolg um
 jc .load_failed
 pop ax
 test al,al
 jz .top1
 cmp al,[ST_VERSECOUNT]
 ja .verse_missing
 mov [ST_HILITE],al
 cmp al,1
 jbe .top1_keep
 dec al                          ; ein Vers Kontext, Ziel bleibt sichtbar
 mov [ST_TOPVERSE],al
 clc
 ret
.top1_keep:
 mov byte [ST_TOPVERSE],1
 clc
 ret
.top1:
 mov byte [ST_HILITE],0
 mov byte [ST_TOPVERSE],1
 clc
 ret
.verse_missing:
 mov byte [ST_HILITE],0
 mov byte [ST_TOPVERSE],1
 mov si,str_err_verse
 call set_status
 mov byte [ST_STATUSCOL],COL_RED
 clc
 ret
.load_failed:
 pop ax                          ; Status/Kopfzeile bleiben beim Alten
 stc
 ret
.invalid:
 pop ax
 mov si,str_err_stelle
 call set_status
 mov byte [ST_STATUSCOL],COL_RED
 stc
 ret

chapter_next:
 mov al,[ST_BOOK]
 mov [ST_LD_BOOK],al
 mov al,[ST_CHAP]
 mov [ST_LD_CHAP],al
 mov al,[ST_BOOK]
 call book_chapters
 cmp [ST_CHAP],al
 jae .next_book
 inc byte [ST_LD_CHAP]
 jmp .go
.next_book:
 cmp byte [ST_BOOK],65
 jae .done
 inc byte [ST_LD_BOOK]
 mov byte [ST_LD_CHAP],1
.go:
 xor al,al
 call goto_chapter
.done:
 ret

chapter_prev:
 mov al,[ST_BOOK]
 mov [ST_LD_BOOK],al
 mov al,[ST_CHAP]
 mov [ST_LD_CHAP],al
 cmp byte [ST_CHAP],1
 jbe .prev_book
 dec byte [ST_LD_CHAP]
 jmp .go
.prev_book:
 cmp byte [ST_BOOK],0
 je .done
 dec byte [ST_LD_BOOK]
 mov al,[ST_LD_BOOK]
 call book_chapters
 mov [ST_LD_CHAP],al
.go:
 xor al,al
 call goto_chapter
.done:
 ret

page_down:
 cmp byte [ST_LASTPAGE],0
 je .scroll
 ; Am Kapitelende: naechstes Kapitel
 mov al,[ST_BOOK]
 call book_chapters
 cmp [ST_CHAP],al
 jb .next_chap
 cmp byte [ST_BOOK],65
 jae .scroll
.next_chap:
 call chapter_next
 ret
.scroll:
 xor ah,ah
 mov al,[ST_PAGEVERSES]
 test al,al
 jnz .have
 mov al,1
.have:
 add al,[ST_TOPVERSE]
 cmp al,[ST_VERSECOUNT]
 jbe .set
 mov al,[ST_VERSECOUNT]
.set:
 mov [ST_TOPVERSE],al
 ret

page_up:
 cmp byte [ST_TOPVERSE],1
 ja .scroll
 cmp byte [ST_BOOK],0
 jne .prev_chap
 cmp byte [ST_CHAP],1
 je .done
.prev_chap:
 call chapter_prev
 ; Ans Ende des vorigen Kapitels (ungefaehr eine Seite)
 mov al,[ST_VERSECOUNT]
 sub al,[ST_PAGEVERSES]
 jnc .set_top
 mov al,1
.set_top:
 test al,al
 jnz .top_ok
 mov al,1
.top_ok:
 mov [ST_TOPVERSE],al
.done:
 ret
.scroll:
 mov al,[ST_TOPVERSE]
 sub al,[ST_PAGEVERSES]
 jnc .set2
 mov al,1
.set2:
 test al,al
 jnz .ok2
 mov al,1
.ok2:
 mov [ST_TOPVERSE],al
 ret

verse_down:
 mov al,[ST_TOPVERSE]
 cmp al,[ST_VERSECOUNT]
 jae .done
 inc byte [ST_TOPVERSE]
.done:
 ret

verse_up:
 cmp byte [ST_TOPVERSE],1
 jbe .done
 dec byte [ST_TOPVERSE]
.done:
 ret

; ---------------------------------------------------------------- Eingabe
; Entprellung als Sicherung: Das Loslassen wird schon ueber DL Bit0
; ignoriert (s. kbd_char). Dieselbe Taste innerhalb der Sperrzeit nur
; einmal annehmen: Funktionstasten 0,35 s (kein Doppel-Schalten durch
; Tastenwiederholung), Buchstaben gar nicht (Doppelbuchstaben wie
; in "Philipper" gehen damit immer), Satzzeichen/Ziffern 0,15 s (gegen
; doppelt gelieferte Zeichen wie "Joh 3,**" auf Johannes' System).
; Rueckgabe CF=1: Taste ignorieren.
; AL = Taste, AH = 1 Buchstabe, 2 Satzzeichen/Ziffer, 0 Funktion.
debounce:
 push bp
 mov bp,sp
 sub sp,4                        ; [bp-2]=jetzt low, [bp-4]=jetzt high
 push bx
 push cx
 push dx
 mov bl,al
 mov bh,ah
 ; Jetzt in Hundertsteln seit Mitternacht -> Stack (nicht
 ; ST_TMP32, das ist die Dateiposition)
 push bx
 mov ah,0x2c
 int 0x21                        ; CH=Std CL=Min DH=Sek DL=1/100
 xor ah,ah
 mov al,ch
 push dx
 push cx
 mov bx,60
 mul bx
 pop cx
 xor ch,ch
 add ax,cx
 mov bx,60
 mul bx                          ; DX:AX = Sekunden
 mov bx,100
 push dx
 mul bx
 mov [bp-2],ax
 mov cx,dx
 pop ax
 mul bx
 add ax,cx
 mov [bp-4],ax
 pop dx
 xor ah,ah
 mov al,dh
 mov bx,100
 mul bx
 add [bp-2],ax
 adc word [bp-4],0
 xor ah,ah
 mov al,dl
 add [bp-2],ax
 adc word [bp-4],0
 pop bx
 cmp bl,[ST_LASTKEY]
 jne .accept
 mov ax,[bp-2]
 sub ax,[ST_LASTKEY_CS]
 mov dx,[bp-4]
 sbb dx,[ST_LASTKEY_CS+2]
 jnz .accept
 cmp bh,0
 je .func_key
 cmp bh,2
 je .punct_key
 jmp .accept                     ; Buchstaben nie entprellen:
 ;                               ; Doppelbuchstaben (Philipper, Himmel)
 ;                               ; muessen immer gehen; Druecken/Loslassen
 ;                               ; trennt DL Bit0 im kbd_char
.punct_key:
 cmp ax,15
 jb .ignore
 jmp .accept
.func_key:
 cmp ax,35
 jb .ignore
.accept:
 mov [ST_LASTKEY],bl
 mov ax,[bp-2]
 mov [ST_LASTKEY_CS],ax
 mov ax,[bp-4]
 mov [ST_LASTKEY_CS+2],ax
 mov byte [ST_T1],1
 jmp .out
.ignore:
 mov byte [ST_T1],0
.out:
 pop dx
 pop cx
 pop bx
 add sp,4                        ; wuerde CF loeschen, daher ST_T1
 pop bp
 cmp byte [ST_T1],0
 je .ret_ignore
 clc
 ret
.ret_ignore:
 stc
 ret

; Ist AL ein Eingabezeichen? CF=1 ja. (Buchstaben, Ziffern, Satzzeichen,
; GEOS-Umlaute; VC-Codes 90h..99h sind Funktionstasten)
is_input_char:
 cmp al,32
 jb .no
 cmp al,126
 jbe .yes
 cmp al,0x80
 je .yes
 cmp al,0x85
 je .yes
 cmp al,0x86
 je .yes
 cmp al,0x8a
 je .yes
 cmp al,0x9a
 je .yes
 cmp al,0x9f
 je .yes
 cmp al,0xa7
 je .yes
 cmp al,0x8e
 je .yes
.no:
 clc
 ret
.yes:
 stc
 ret

kbd_char:
 push es
 pop ds
 call refresh_segments
 test dl,0x01
 jnz .done                       ; Loslassen (DL Bit0, im Test: Druck=4,
 ;                               ; Wiederholung=2, Loslassen=1) ignorieren
 cmp byte [ST_DATOK],0
 jne .done
 mov al,cl
 ; Eingabezeichen oder Funktion?
 push ax
 call is_input_char
 pop ax
 jc .input_char_key
 xor ah,ah
 call debounce
 jc .done
 jmp .func_key
.input_char_key:
 ; Leertaste bei leerer Eingabe = Seite vor (Lesemodus)
 cmp al,' '
 jne .not_space
 cmp byte [ST_INLEN],0
 jne .not_space
 cmp byte [ST_MODE],MODE_READ
 jne .not_space
 xor ah,ah
 call debounce
 jc .done
 call page_down
 jmp .redraw
.not_space:
 ; Buchstaben/Ziffern nie entprellen (Philipper, Offenbarung 22),
 ; nur Satzzeichen strenger (gegen "Joh 3,**")
 mov ah,2
 cmp al,'0'
 jb .debounce_input
 cmp al,'9'
 jbe .letter_key
 cmp al,'A'
 jb .debounce_input
 cmp al,'Z'
 jbe .letter_key
 cmp al,'a'
 jb .debounce_input
 cmp al,'z'
 ja .debounce_input
.letter_key:
 mov ah,1
.debounce_input:
 call debounce
 jc .done
 mov al,cl                       ; Zeichen (Entprellung zerstoert AL)
 ; In Buch-/Trefferliste keine Texteingabe
 cmp byte [ST_MODE],MODE_READ
 jne .done
 ; Zeichen anhaengen (max. 40)
 cmp byte [ST_INLEN],40
 jae .done
 push es
 mov es,[ST_BUFSEG]
 xor bh,bh
 mov bl,[ST_INLEN]
 mov [es:SCR_INPUT+bx],al
 inc bx
 mov byte [es:SCR_INPUT+bx],0
 pop es
 inc byte [ST_INLEN]
 jmp .redraw
.func_key:
 mov al,cl
 cmp al,27                       ; Esc
 je .esc
 cmp al,13                       ; Eingabe
 je .enter
 cmp al,8                        ; Ruecktaste
 je .backspace
 cmp al,9                        ; Tab: Stelle/Wort wechseln
 je .tab
 cmp al,0x90                     ; VC_UP
 je .up
 cmp al,0x91                     ; VC_DOWN
 je .down
 cmp al,0x92                     ; VC_RIGHT
 je .right
 cmp al,0x93                     ; VC_LEFT
 je .left
 cmp al,0x96                     ; Bild auf (Annahme VC_PREVIOUS)
 je .pgup
 cmp al,0x97                     ; Bild ab (Annahme VC_NEXT)
 je .pgdn
 jmp .done
.esc:
 cmp byte [ST_MODE],MODE_READ
 jne .esc_mode
 cmp byte [ST_INLEN],0
 je .done
 call input_clear
 jmp .redraw
.esc_mode:
 mov byte [ST_MODE],MODE_READ
 call status_clear
 jmp .redraw
.enter:
 cmp byte [ST_MODE],MODE_BOOKS
 je .enter_book
 cmp byte [ST_MODE],MODE_HITS
 je .enter_hit
 cmp byte [ST_MODE],MODE_READ
 jne .done
 cmp byte [ST_INLEN],0
 je .pgdn
 call execute_input
 jmp .redraw
.enter_book:
 mov al,[ST_SELBOOK]
 mov [ST_LD_BOOK],al
 mov byte [ST_LD_CHAP],1
 mov byte [ST_MODE],MODE_READ
 xor al,al
 call goto_chapter
 jmp .redraw
.enter_hit:
 call hit_jump
 jmp .redraw
.backspace:
 cmp byte [ST_INLEN],0
 je .done
 dec byte [ST_INLEN]
 push es
 mov es,[ST_BUFSEG]
 xor bh,bh
 mov bl,[ST_INLEN]
 mov byte [es:SCR_INPUT+bx],0
 pop es
 jmp .redraw
.tab:
 xor byte [ST_INMODE],1
 jmp .redraw
.up:
 cmp byte [ST_MODE],MODE_BOOKS
 je .book_up
 cmp byte [ST_MODE],MODE_HITS
 je .hit_up
 call verse_up
 jmp .redraw
.down:
 cmp byte [ST_MODE],MODE_BOOKS
 je .book_down
 cmp byte [ST_MODE],MODE_HITS
 je .hit_down
 call verse_down
 jmp .redraw
.right:
 cmp byte [ST_MODE],MODE_BOOKS
 je .book_right
 cmp byte [ST_MODE],MODE_READ
 jne .done
 call chapter_next
 jmp .redraw
.left:
 cmp byte [ST_MODE],MODE_BOOKS
 je .book_left
 cmp byte [ST_MODE],MODE_READ
 jne .done
 call chapter_prev
 jmp .redraw
.pgup:
 cmp byte [ST_MODE],MODE_HITS
 je .hit_pgup
 cmp byte [ST_MODE],MODE_READ
 jne .done
 call page_up
 jmp .redraw
.pgdn:
 cmp byte [ST_MODE],MODE_HITS
 je .hit_pgdn
 cmp byte [ST_MODE],MODE_READ
 jne .done
 call page_down
 jmp .redraw
.book_up:
 cmp byte [ST_SELBOOK],0
 je .done
 dec byte [ST_SELBOOK]
 jmp .redraw
.book_down:
 cmp byte [ST_SELBOOK],65
 jae .done
 inc byte [ST_SELBOOK]
 jmp .redraw
.book_right:
 add byte [ST_SELBOOK],22
 cmp byte [ST_SELBOOK],66
 jb .redraw
 sub byte [ST_SELBOOK],22
 jmp .done
.book_left:
 cmp byte [ST_SELBOOK],22
 jb .done
 sub byte [ST_SELBOOK],22
 jmp .redraw
.hit_up:
 cmp word [ST_HITSEL],0
 je .done
 dec word [ST_HITSEL]
 call hit_ensure_visible
 jmp .redraw
.hit_down:
 mov ax,[ST_HITSEL]
 inc ax
 cmp ax,[ST_HITCOUNT]
 jae .done
 mov [ST_HITSEL],ax
 call hit_ensure_visible
 jmp .redraw
.hit_pgup:
 mov ax,[ST_HITSEL]
 sub ax,10
 jnc .hit_set
 xor ax,ax
.hit_set:
 mov [ST_HITSEL],ax
 call hit_ensure_visible
 jmp .redraw
.hit_pgdn:
 mov ax,[ST_HITSEL]
 add ax,10
 cmp ax,[ST_HITCOUNT]
 jb .hit_set2
 mov ax,[ST_HITCOUNT]
 test ax,ax
 jz .done
 dec ax
.hit_set2:
 mov [ST_HITSEL],ax
 call hit_ensure_visible
 jmp .redraw
.redraw:
 call redraw_full
.done:
 retf

input_clear:
 mov byte [ST_INLEN],0
 push es
 mov es,[ST_BUFSEG]
 mov byte [es:SCR_INPUT],0
 pop es
 ret

; Auswahl in Trefferliste sichtbar halten (10 Zeilen Reserve)
hit_ensure_visible:
 mov ax,[ST_HITSEL]
 cmp ax,[ST_HITTOP]
 jae .below_ok
 mov [ST_HITTOP],ax
 ret
.below_ok:
 mov ax,[ST_HITTOP]
 add ax,12
 cmp [ST_HITSEL],ax
 jb .done
 mov ax,[ST_HITSEL]
 sub ax,11
 mov [ST_HITTOP],ax
.done:
 ret

; Zum ausgewaehlten Treffer springen
hit_jump:
 mov ax,[ST_HITSEL]
 cmp ax,[ST_HITCOUNT]
 jae .done
 mov bx,HIT_SIZE
 mul bx
 add ax,BUF_HITS
 push es
 mov es,[ST_BUFSEG2]
 mov bx,ax
 mov al,[es:bx]
 cmp al,66
 jae .bad_hit
 mov [ST_LD_BOOK],al
 mov al,[es:bx+1]
 test al,al
 jz .bad_hit
 mov [ST_LD_CHAP],al
 mov al,[es:bx+2]
 test al,al
 jz .bad_hit
 pop es
 mov byte [ST_MODE],MODE_READ
 call goto_chapter               ; AL = Vers, prueft Kapitelbereich
.done:
 ret
.bad_hit:
 pop es
 mov si,str_err_load
 call set_status
 mov byte [ST_STATUSCOL],COL_RED
 ret

; Eingabe ausfuehren (Stelle oder Wort)
execute_input:
 cmp byte [ST_INMODE],0
 jne .word
 call parse_stelle
 jc .stelle_err
 call input_clear
 ret
.stelle_err:
 mov si,str_err_stelle
 call set_status
 mov byte [ST_STATUSCOL],COL_RED
 ret
.word:
 call search_word
 call input_clear
 ret

; ---------------------------------------------------------------- Maus
; Annahme: CX=x, DX=y der Auswahl (Fensterkoordinaten)
start_select:
 push es
 pop ds
 call refresh_segments
 cmp byte [ST_DATOK],0
 jne .done
 push bx
 push cx
 push dx
 ; Schaltflaechenleiste unten?
 mov ax,[ST_H]
 sub ax,40
 cmp dx,ax
 jb .not_buttons
 mov ax,[ST_H]
 sub ax,8
 cmp dx,ax
 ja .done_pop
 ; Knopfindex aus x
 mov ax,[ST_W]
 sub ax,50
 mov bx,6
 push dx
 xor dx,dx
 div bx
 pop dx
 mov [ST_BTNW],ax
 mov ax,cx
 sub ax,10
 jc .done_pop
 mov bx,[ST_BTNW]
 add bx,6
 xor dx,dx
 div bx                          ; AX = Index
 cmp ax,6
 jae .done_pop
 call act_button
 jmp .redraw_pop
.not_buttons:
 cmp byte [ST_MODE],MODE_BOOKS
 je .books_click
 cmp byte [ST_MODE],MODE_HITS
 je .hits_click
 cmp byte [ST_MODE],MODE_READ
 jne .done_pop
 ; Textbereich: obere Haelfte zurueck, untere vor
 mov ax,[ST_TEXTY]
 add ax,[ST_LH]
 cmp dx,ax
 jb .done_pop
 cmp dx,[ST_TEXTBOT]
 ja .done_pop
 mov ax,[ST_TEXTY]
 add ax,[ST_TEXTBOT]
 shr ax,1
 cmp dx,ax
 jae .page_fwd
 call page_up
 jmp .redraw_pop
.page_fwd:
 call page_down
 jmp .redraw_pop
.books_click:
 ; Spalte/Zeile aus x/y
 mov ax,[ST_W]
 sub ax,20
 mov bx,3
 push dx
 xor dx,dx
 div bx
 pop dx
 mov [ST_T1],ax                  ; Spaltenbreite
 mov ax,cx
 sub ax,10
 jc .done_pop
 xor dx,dx
 div word [ST_T1]                ; AX=Spalte (DX wieder y? nein!)
 jmp .books_row
.books_row:
 push ax                         ; Spalte
 mov ax,[ST_TEXTBOT]
 sub ax,[ST_TEXTY]
 mov bx,22
 push dx
 xor dx,dx
 div bx
 pop dx
 mov [ST_T2],ax                  ; Zeilenhoehe
 pop ax
 mov bx,22
 mul bx                          ; AX = Spalte*22
 mov [ST_T3],ax
 ; y aus Stack holen: DX wurde zerstoert, Original liegt auf Stack
 mov bx,sp
 mov ax,[bx]                     ; gespeichertes DX (y)
 sub ax,[ST_TEXTY]
 jc .done_pop
 xor dx,dx
 div word [ST_T2]                ; AX=Zeile
 cmp ax,22
 jae .done_pop
 add ax,[ST_T3]
 cmp ax,66
 jae .done_pop
 mov [ST_LD_BOOK],al
 mov [ST_SELBOOK],al
 mov byte [ST_LD_CHAP],1
 mov byte [ST_MODE],MODE_READ
 xor al,al
 call goto_chapter
 jmp .redraw_pop
.hits_click:
 mov ax,dx
 sub ax,[ST_TEXTY]
 jc .done_pop
 xor dx,dx
 div word [ST_LH]                ; AX=Zeile
 add ax,[ST_HITTOP]
 cmp ax,[ST_HITCOUNT]
 jae .done_pop
 mov [ST_HITSEL],ax
 call hit_jump
 jmp .redraw_pop
.redraw_pop:
 call redraw_full
.done_pop:
 pop dx
 pop cx
 pop bx
.done:
 retf

; Schaltflaeche AL = 0..5: Buch, <Kap, Kap>, Stelle, Wort, Spalten
act_button:
 cmp al,0
 je .buch
 cmp al,1
 je .prev
 cmp al,2
 je .next
 cmp al,3
 je .stelle
 cmp al,4
 je .wort
 cmp al,5
 je .spalten
 ret
.buch:
 mov al,[ST_BOOK]
 mov [ST_SELBOOK],al
 mov byte [ST_MODE],MODE_BOOKS
 call status_clear
 ret
.prev:
 mov byte [ST_MODE],MODE_READ
 call chapter_prev
 ret
.next:
 mov byte [ST_MODE],MODE_READ
 call chapter_next
 ret
.stelle:
 mov byte [ST_INMODE],0
 mov byte [ST_MODE],MODE_READ
 ret
.wort:
 mov byte [ST_INMODE],1
 mov byte [ST_MODE],MODE_READ
 ret
.spalten:
 cmp byte [ST_COLS],2
 je .one
 mov byte [ST_COLS],2
 ret
.one:
 mov byte [ST_COLS],1
 ret

; ---------------------------------------------------------------- Normalisieren
; Zeichen klein schreiben (GEOS-Umlaute): AL -> AL
to_lower:
 cmp al,'A'
 jb .umlaut
 cmp al,'Z'
 ja .umlaut
 add al,32
 ret
.umlaut:
 cmp al,0x80
 je .ae
 cmp al,0x85
 je .oe
 cmp al,0x86
 je .ue
 ret
.ae:
 mov al,0x8a
 ret
.oe:
 mov al,0x9a
 ret
.ue:
 mov al,0x9f
 ret

; Buchnamen normalisieren: Quelle SI (Segment ST_NZ_SEG, 0=CS, sonst
; Puffer), Laenge CX (0=NUL-terminiert), Ziel DI im Puffer.
; Leerzeichen/Punkte fallen weg, klein, ae/oe/ue/ss ausgeschrieben.
; So passen "Roem", "Röm" (GEOS-Byte) und "RÖMER" alle zusammen.
normalize_name:
 push bx
 push cx
 push dx
 push si
 push di
 push es
 mov es,[ST_BUFSEG]
 mov dx,di
 add dx,46                       ; Zielgrenze (Puffer 48 Byte)
 xor bx,bx                       ; gelesene Zeichen
.loop:
 test cx,cx
 jz .nul_term
 cmp bx,cx
 jae .done
.nul_term:
 cmp word [ST_NZ_SEG],0
 je .from_cs
 push es
 mov es,[ST_NZ_SEG]
 mov al,[es:si]
 pop es
 jmp .have
.from_cs:
 mov al,[cs:si]
.have:
 test cx,cx
 jnz .not_nul_check
 test al,al
 jz .done
.not_nul_check:
 inc si
 inc bx
 cmp al,' '
 je .loop
 cmp al,'.'
 je .loop
 call to_lower
 cmp al,0x8a
 je .expand_ae
 cmp al,0x9a
 je .expand_oe
 cmp al,0x9f
 je .expand_ue
 cmp al,0xa7
 je .expand_ss
 cmp di,dx
 ja .done
 mov [es:di],al
 inc di
 jmp .loop
.expand_ae:
 cmp di,dx
 jae .done
 mov word [es:di],'ea'           ; "ae" little endian
 add di,2
 jmp .loop
.expand_oe:
 cmp di,dx
 jae .done
 mov word [es:di],'eo'
 add di,2
 jmp .loop
.expand_ue:
 cmp di,dx
 jae .done
 mov word [es:di],'eu'
 add di,2
 jmp .loop
.expand_ss:
 cmp di,dx
 jae .done
 mov word [es:di],'ss'
 add di,2
 jmp .loop
.done:
 mov byte [es:di],0
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 ret

; NORM1 und NORM2 vergleichen: CF=0 wenn gleich
norm_equal:
 push bx
 push es
 mov es,[ST_BUFSEG]
 xor bx,bx
.loop:
 mov al,[es:SCR_NORM1+bx]
 cmp al,[es:SCR_NORM2+bx]
 jne .not_equal
 test al,al
 jz .equal
 inc bx
 cmp bx,47
 jb .loop
.equal:
 clc
 jmp .out
.not_equal:
 stc
.out:
 pop es
 pop bx
 ret

; ---------------------------------------------------------------- Stellensuche
; Eingabe wie "Joh 3,16", "Johannes 3:16", "Ps 23", "1. Mose 1,1",
; "Roem 8,28". Rueckgabe CF=1 bei Fehler, sonst Sprung ausgefuehrt.
; Verfahren: jede Aufteilung Buchteil|Rest probieren (laengster Buchteil
; zuerst), Buchteil normalisiert mit Name/Abkuerzungen vergleichen,
; Rest als Kapitel[,Vers] lesen.
parse_stelle:
 push bp
 mov bp,sp
 sub sp,12
 ; [bp-2]=Aufteilung i, [bp-4]=Buch, [bp-6]=Kapitel, [bp-8]=Vers
 ; [bp-10]=Namensfeld (0,20,30), [bp-12]=Restposition
 push bx
 push cx
 push dx
 push si
 push di
 xor ah,ah
 mov al,[ST_INLEN]
 mov [bp-2],ax
.split_loop:
 cmp word [bp-2],1
 jb .fail
 ; Buchteil Eingabe[0..i) normalisieren
 mov ax,[ST_BUFSEG]
 mov [ST_NZ_SEG],ax
 mov si,SCR_INPUT
 mov cx,[bp-2]
 mov di,SCR_NORM1
 call normalize_name
 ; leer?
 push es
 mov es,[ST_BUFSEG]
 cmp byte [es:SCR_NORM1],0
 pop es
 je .next_split
 mov word [bp-4],0
.book_loop:
 cmp word [bp-4],66
 jae .next_split
 mov word [bp-10],0
.field_loop:
 ; Name/Abkuerzung normalisieren
 mov word [ST_NZ_SEG],0
 mov bx,[bp-4]
 call book_name_ptr              ; SI = Satz
 add si,[bp-10]
 xor cx,cx
 mov di,SCR_NORM2
 call normalize_name
 call norm_equal
 jnc .book_found
 cmp word [bp-10],0
 je .field1
 cmp word [bp-10],20
 je .field2
 inc word [bp-4]
 jmp .book_loop
.field1:
 mov word [bp-10],20
 jmp .field_loop
.field2:
 mov word [bp-10],30
 jmp .field_loop
.book_found:
 ; Rest ab Position i lesen: [Leerzeichen] Kapitel [,|:] Vers
 mov ax,[bp-2]
 mov [bp-12],ax
 call parse_rest                 ; nutzt [bp-12], setzt [bp-6]/[bp-8]
 jnc .rest_ok
 ; Buch passte, Rest nicht: andere Aufteilung versuchen
.next_split:
 dec word [bp-2]
 jmp .split_loop
.rest_ok:
 ; Kapitel gueltig?
 mov ax,[bp-4]
 call book_chapters
 xor ah,ah
 cmp [bp-6],ax
 ja .fail
 cmp word [bp-6],1
 jb .fail
 mov ax,[bp-4]
 mov [ST_LD_BOOK],al
 mov ax,[bp-6]
 mov [ST_LD_CHAP],al
 mov byte [ST_MODE],MODE_READ
 mov ax,[bp-8]
 call goto_chapter               ; AL = Vers (0=Anfang)
 jc .fail
 ; Status: gefundene Stelle anzeigen, falls Vers gewaehlt
 cmp word [bp-8],0
 je .ok
 call status_clear
 mov bx,[bp-4]
 call book_name_ptr
 call status_append_cs
 mov si,str_space
 call status_append_cs
 mov ax,[bp-6]
 call status_append_num
 mov si,str_comma
 call status_append_cs
 mov ax,[bp-8]
 call status_append_num
.ok:
 mov word [bp-10],1
 jmp .out
.fail:
 mov word [bp-10],0
.out:
 cmp word [bp-10],0
 je .ret_no
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,12
 pop bp
 clc
 ret
.ret_no:
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,12
 pop bp
 stc
 ret

; Rest der Eingabe ab [bp-12] (Rahmen von parse_stelle) lesen.
; Setzt [bp-6]=Kapitel (Vorgabe 1), [bp-8]=Vers (0=keiner). CF=Fehler.
parse_rest:
 push bx
 push si
 push es
 mov es,[ST_BUFSEG]
 mov word [bp-6],1
 mov word [bp-8],0
 call rest_skip_spaces
 ; Ende erreicht: nur Buchname -> Kapitel 1
 mov bx,[bp-12]
 xor ah,ah
 mov al,[ST_INLEN]
 cmp bx,ax
 jae .ok
 ; Kapitelzahl
 call rest_parse_num
 jc .err
 mov [bp-6],ax
 call rest_skip_spaces
 mov bx,[bp-12]
 xor ah,ah
 mov al,[ST_INLEN]
 cmp bx,ax
 jae .ok
 mov al,[es:SCR_INPUT+bx]
 cmp al,','
 je .verse
 cmp al,':'
 je .verse
 cmp al,'.'
 je .verse
 cmp al,'*'
 je .verse
 jmp .err
.verse:
 inc word [bp-12]
 call rest_skip_spaces
 call rest_parse_num
 jc .err
 mov [bp-8],ax
 call rest_skip_spaces
 mov bx,[bp-12]
 xor ah,ah
 mov al,[ST_INLEN]
 cmp bx,ax
 jb .err
.ok:
 clc
 jmp .out
.err:
 stc
.out:
 pop es
 pop si
 pop bx
 ret

; Leerzeichen im Rest ueberspringen (ES=Puffer, Rahmen parse_stelle)
rest_skip_spaces:
 push bx
.loop:
 mov bx,[bp-12]
 xor ah,ah
 mov al,[ST_INLEN]
 cmp bx,ax
 jae .done
 cmp byte [es:SCR_INPUT+bx],' '
 jne .done
 inc word [bp-12]
 jmp .loop
.done:
 pop bx
 ret

; Zahl im Rest lesen -> AX, CF wenn keine Ziffer (ES=Puffer)
rest_parse_num:
 push bx
 push cx
 xor ax,ax
 xor cx,cx                       ; Ziffern gezaehlt
.loop:
 mov bx,[bp-12]
 push ax
 xor ah,ah
 mov al,[ST_INLEN]
 cmp bx,ax
 pop ax
 jae .done
 mov bl,[es:SCR_INPUT+bx]
 cmp bl,'0'
 jb .done
 cmp bl,'9'
 ja .done
 ; AX = AX*10 + Ziffer
 push bx
 mov bx,10
 mul bx
 pop bx
 xor bh,bh
 sub bl,'0'
 add ax,bx
 inc word [bp-12]
 inc cx
 cmp ax,999
 ja .too_big
 jmp .loop
.too_big:
 stc
 jmp .out
.done:
 test cx,cx
 jz .no_digit
 clc
 jmp .out
.no_digit:
 stc
.out:
 pop cx
 pop bx
 ret

; ---------------------------------------------------------------- Stichwortsuche
; Alle Worte muessen im Vers vorkommen (Teilwort, Gross/Klein egal,
; GEOS-Umlaute klein geschrieben verglichen). Luther-Text, alle Kapitel.
; Synchron mit Fortschritt alle 64 Kapitel. Max. 400 Treffer speichern,
; Gesamtzahl weiterzaehlen.
search_word:
 push bp
 mov bp,sp
 sub sp,12
 ; [bp-2]=globales Kapitel, [bp-4]=Buch, [bp-6]=Kapitel im Buch,
 ; [bp-8]=Vers, [bp-10]=Versanfang, [bp-12]=Verslaenge
 push bx
 push cx
 push dx
 push si
 push di
 call prepare_terms
 cmp byte [ST_TERMCOUNT],0
 je .no_terms
 mov word [ST_HITCOUNT],0
 mov word [ST_HITTOTAL],0
 mov byte [ST_HITMORE],0
 mov word [ST_HITTOP],0
 mov word [ST_HITSEL],0
 mov word [bp-2],0
 mov word [bp-4],0
 mov word [bp-6],1
 mov byte [ST_MODE],MODE_SEARCH
 mov word [ST_SEARCHCHAP],0
 call redraw_full
 ; Datei oeffnen und sequentiell alle Datensaetze lesen: Jeder
 ; Kopf wird gegen Buch/Kapitel/Uebersetzung verifiziert, Luther
 ; wird entpackt und durchsucht, Elberfelder per FilePos relativ
 ; uebersprungen (naechster Kopf faengt falsche Position ab).
 call open_bibel
 jc .search_done
 mov word [ST_FS_LO],19238       ; Daten-Offset
 mov word [ST_FS_HI],0
 call file_pos_abs
 jc .search_done
.chap_loop:
 mov ax,[bp-2]
 cmp ax,[ST_TOTALCH]
 jae .search_done
 ; Fortschritt alle 64 Kapitel
 mov ax,[bp-2]
 and ax,63
 jnz .no_progress
 mov ax,[bp-2]
 mov [ST_SEARCHCHAP],ax
 call redraw_full
.no_progress:
 ; Luther-Datensatz dieses Kapitels laden + verifizieren
 mov ax,[bp-4]
 mov [ST_LD_BOOK],al
 mov ax,[bp-6]
 mov [ST_LD_CHAP],al
 mov byte [ST_LOADTRANS],0
 call read_record_header
 jc .search_done
 mov word [ST_LD_DEST],BUF_L
 call finish_record
 mov [ST_RAWL],ax
 jc .search_done
 ; Verse durchgehen
 mov word [bp-8],1
 mov word [bp-10],BUF_L
.verse_loop:
 ; Verslaenge bestimmen
 mov si,[bp-10]
 mov ax,BUF_L
 add ax,[ST_RAWL]
 cmp si,ax
 jae .chap_done
 xor cx,cx
 push es
 mov es,[ST_BUFSEG]
.len_loop:
 mov bx,si
 add bx,cx
 mov ax,BUF_L
 add ax,[ST_RAWL]
 cmp bx,ax
 jae .len_done
 cmp byte [es:bx],0x0a
 je .len_done
 inc cx
 jmp .len_loop
.len_done:
 pop es
 mov [bp-12],cx
 ; Passt der Vers?
 mov si,[bp-10]
 ; CX = Laenge
 call verse_matches
 jnc .no_hit
 ; Treffer zaehlen/speichern
 inc word [ST_HITTOTAL]
 cmp word [ST_HITCOUNT],HIT_MAX
 jae .hit_more
 mov ax,[ST_HITCOUNT]
 mov bx,HIT_SIZE
 mul bx
 add ax,BUF_HITS
 mov di,ax
 push es
 mov es,[ST_BUFSEG2]
 mov ax,[bp-4]
 mov [es:di],al
 mov ax,[bp-6]
 mov [es:di+1],al
 mov ax,[bp-8]
 mov [es:di+2],al
 mov byte [es:di+3],0
 ; Textanfang kopieren (max. 31 Zeichen)
 mov si,[bp-10]
 mov cx,[bp-12]
 cmp cx,31
 jbe .copy_len_ok
 mov cx,31
.copy_len_ok:
 add di,4
 test cx,cx
 jz .copy_done
.copy_loop:
 push es
 mov es,[ST_BUFSEG]
 mov al,[es:si]
 pop es
 mov [es:di],al
 inc si
 inc di
 loop .copy_loop
.copy_done:
 mov byte [es:di],0
 pop es
 inc word [ST_HITCOUNT]
 jmp .no_hit
.hit_more:
 mov byte [ST_HITMORE],1
.no_hit:
 ; Naechster Vers
 mov ax,[bp-12]
 inc ax                          ; + 0x0A
 add [bp-10],ax
 inc word [bp-8]
 jmp .verse_loop
.chap_done:
 ; Elberfelder-Datensatz: Kopf pruefen, Daten ueberspringen
 mov byte [ST_LOADTRANS],1
 call read_record_header
 jc .search_done
 mov ax,[ST_T7]
 call file_skip
 jc .search_done
 inc word [bp-2]
 inc word [bp-6]
 mov ax,[bp-4]
 call book_chapters
 xor ah,ah
 cmp [bp-6],ax
 jbe .chap_loop
 inc word [bp-4]
 mov word [bp-6],1
 jmp .chap_loop
.search_done:
 ; Aktuelles Kapitel wieder laden (Puffer wurde benutzt)
 mov al,[ST_BOOK]
 mov [ST_LD_BOOK],al
 mov al,[ST_CHAP]
 mov [ST_LD_CHAP],al
 call load_current_chapter
 cmp word [ST_HITTOTAL],0
 je .no_hits
 mov byte [ST_MODE],MODE_HITS
 call status_clear
 cmp byte [ST_HITMORE],0
 jne .more_status
 mov ax,[ST_HITTOTAL]
 call status_append_num
 mov si,str_hits_suffix
 call status_append_cs
 jmp .out
.more_status:
 mov si,str_over
 call status_append_cs
 mov ax,[ST_HITTOTAL]
 call status_append_num
 mov si,str_hits_suffix2
 call status_append_cs
 jmp .out
.no_hits:
 mov byte [ST_MODE],MODE_READ
 mov si,str_no_hits
 call set_status
 mov byte [ST_STATUSCOL],COL_RED
 jmp .out
.no_terms:
 mov si,str_err_word
 call set_status
 mov byte [ST_STATUSCOL],COL_RED
.out:
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,12
 pop bp
 ret

; Suchbegriffe aus Eingabe: klein, durch NUL getrennt nach SCR_TERMS,
; Abschluss mit doppeltem NUL. ST_TERMCOUNT setzen.
prepare_terms:
 push bx
 push cx
 push si
 push di
 push es
 mov es,[ST_BUFSEG]
 mov byte [ST_TERMCOUNT],0
 xor si,si                       ; Position in Eingabe
 mov di,SCR_TERMS
.term_loop:
 ; Leerzeichen ueberspringen
 xor ah,ah
 mov al,[ST_INLEN]
 cmp si,ax
 jae .done
 cmp byte [es:SCR_INPUT+si],' '
 jne .term_start
 inc si
 jmp .term_loop
.term_start:
 cmp byte [ST_TERMCOUNT],4
 jae .done
 inc byte [ST_TERMCOUNT]
.copy:
 xor ah,ah
 mov al,[ST_INLEN]
 cmp si,ax
 jae .term_end
 mov al,[es:SCR_INPUT+si]
 cmp al,' '
 je .term_end
 call to_lower
 cmp di,SCR_TERMS+125
 jae .term_end
 mov [es:di],al
 inc si
 inc di
 jmp .copy
.term_end:
 mov byte [es:di],0
 inc di
 jmp .term_loop
.done:
 mov byte [es:di],0
 pop es
 pop di
 pop si
 pop cx
 pop bx
 ret

; Vers SI/CX (im Puffer) enthaelt alle Suchbegriffe? CF=1 ja.
verse_matches:
 push bp
 mov bp,sp
 sub sp,8
 ; [bp-2]=Versanfang, [bp-4]=Verslaenge, [bp-6]=Begriffszeiger
 push bx
 push cx
 push dx
 push si
 push di
 push es
 mov [bp-2],si
 mov [bp-4],cx
 mov word [bp-6],SCR_TERMS
.term_loop:
 mov es,[ST_BUFSEG]
 mov bx,[bp-6]
 cmp byte [es:bx],0
 je .all_found
 ; Begriffslaenge
 xor dx,dx
.tlen:
 mov bx,[bp-6]
 add bx,dx
 cmp byte [es:bx],0
 je .tlen_done
 inc dx
 jmp .tlen
.tlen_done:
 ; Teilwortsuche im Vers
 mov si,[bp-2]
 mov cx,[bp-4]
 sub cx,dx
 jc .not_found                   ; Begriff laenger als Vers
 inc cx                          ; moegliche Startpositionen
.pos_loop:
 push cx
 push si
 xor bx,bx                       ; Vergleichsposition im Begriff
.cmp_loop:
 cmp bx,dx
 jae .found_here
 mov di,si
 add di,bx
 mov al,[es:di]
 call to_lower
 push bx
 add bx,[bp-6]
 mov ah,[es:bx]
 pop bx
 cmp al,ah
 jne .cmp_fail
 inc bx
 jmp .cmp_loop
.found_here:
 pop si
 pop cx
 jmp .next_term
.cmp_fail:
 pop si
 pop cx
 inc si
 loop .pos_loop
 jmp .not_found
.next_term:
 mov ax,dx
 inc ax
 add [bp-6],ax
 jmp .term_loop
.all_found:
 mov byte [ST_T1],1
 jmp .out
.not_found:
 mov byte [ST_T1],0
.out:
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,8                        ; wuerde CF loeschen, daher ST_T1
 pop bp
 cmp byte [ST_T1],0
 je .ret_no
 stc
 ret
.ret_no:
 clc
 ret

; ---------------------------------------------------------------- Daten
width_caps:
 db 67,67,72,72,61,56,72,72,33,39,67,61,89
 db 72,72,56,72,67,67,61,72,67,94,67,67,61
width_lower:
 db 56,56,50,56,56,28,56,56,28,28,50,28,83
 db 56,56,56,56,33,50,28,56,50,72,50,50,50
str_geobibel: db "GeoBibel",0
str_luther: db "Luther 1912",0
str_elberfelder: db "Elberfelder 1905",0
str_books_title: db "Buch w",0x8a,"hlen",0
str_hits_title: db "Treffer",0
str_search_title: db "Suche",0
str_searching: db "Suche l",0x8a,"uft ... Kapitel ",0
str_of: db " von ",0
str_err_dat1: db "BIBEL.DAT nicht gefunden -",0
str_err_dat2: db "bitte in GEOWORKS\DOCUMENT\BIBEL legen",0
str_err_dat3: db "(App in WORLD). Danach GeoBibel neu starten.",0
str_err_load: db "Kapitel konnte nicht geladen werden.",0
str_err_mem: db "Kein Speicher f",0x9f,"r die Puffer.",0
str_err_corrupt1: db "BIBEL.DAT ist besch",0x8a,"digt oder unvollst",0x8a,"ndig -",0
str_err_corrupt2: db "bitte BIBEL.DAT erneut nach DOCUMENT\BIBEL kopieren.",0
str_hint: db "Stelle eingeben, z. B. Joh 3,16 - Tab: Wortsuche - Pfeile bl",0x8a,"ttern",0
str_stelle_label: db "Stelle: ",0
str_wort_label: db "Wort: ",0
str_err_stelle: db "Stelle nicht gefunden - z. B. Joh 3,16 oder Ps 23",0
str_err_verse: db "Diesen Vers gibt es in diesem Kapitel nicht.",0
str_err_word: db "Bitte ein Suchwort eingeben.",0
str_no_hits: db "Keine Treffer gefunden.",0
str_hits_suffix: db " Treffer - Eingabe/Klick springt zur Stelle - Esc zur",0x9f,"ck",0
str_over: db 0x86,"ber ",0
str_hits_suffix2: db " Treffer (erste 400 gezeigt) - Esc zur",0x9f,"ck",0
str_space: db " ",0
str_comma: db ",",0
str_btn_buch: db "Buch",0
str_btn_prev: db "< Kap",0
str_btn_next: db "Kap >",0
str_btn_stelle: db "Stelle",0
str_btn_wort: db "Wort",0
str_btn_spalten: db "Spalten",0
button_labels: dw str_btn_buch,str_btn_prev,str_btn_next,str_btn_stelle,str_btn_wort,str_btn_spalten
; Absolute Pfade zuerst, BIBEL.DAT gehoert nach
; GEOWORKS\DOCUMENT\BIBEL (App selbst bleibt in WORLD);
; WORLD ist nur Rueckfall fuer alte Ablage.
path1: db "C:\GEOWORKS\DOCUMENT\BIBEL\BIBEL.DAT",0
path2: db "D:\GEOWORKS\DOCUMENT\BIBEL\BIBEL.DAT",0
path3: db "\GEOWORKS\DOCUMENT\BIBEL\BIBEL.DAT",0
path4: db "C:\GEOWORKS\WORLD\BIBEL.DAT",0
path5: db "D:\GEOWORKS\WORLD\BIBEL.DAT",0
path6: db "\GEOWORKS\WORLD\BIBEL.DAT",0
path7: db "DOCUMENT\BIBEL\BIBEL.DAT",0
path8: db "WORLD\BIBEL.DAT",0
path9: db "BIBEL.DAT",0
path_table: dw path1,path2,path3,path4,path5,path6,path7,path8,path9,0
; Buecher: Name (20 Byte), Abkuerzung 1 (10), Abkuerzung 2 (10)
book_table:
 db 49,46,32,77,111,115,101,0,0,0,0,0,0,0,0,0,0,0,0,0,49,77,111,0,0,0,0,0,0,0,71,101,110,0,0,0,0,0,0,0 ; 1. Mose
 db 50,46,32,77,111,115,101,0,0,0,0,0,0,0,0,0,0,0,0,0,50,77,111,0,0,0,0,0,0,0,69,120,0,0,0,0,0,0,0,0 ; 2. Mose
 db 51,46,32,77,111,115,101,0,0,0,0,0,0,0,0,0,0,0,0,0,51,77,111,0,0,0,0,0,0,0,76,101,118,0,0,0,0,0,0,0 ; 3. Mose
 db 52,46,32,77,111,115,101,0,0,0,0,0,0,0,0,0,0,0,0,0,52,77,111,0,0,0,0,0,0,0,78,117,109,0,0,0,0,0,0,0 ; 4. Mose
 db 53,46,32,77,111,115,101,0,0,0,0,0,0,0,0,0,0,0,0,0,53,77,111,0,0,0,0,0,0,0,68,116,110,0,0,0,0,0,0,0 ; 5. Mose
 db 74,111,115,117,97,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,74,111,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Josua
 db 82,105,99,104,116,101,114,0,0,0,0,0,0,0,0,0,0,0,0,0,82,105,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Richter
 db 82,117,116,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,82,117,116,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Rut
 db 49,46,32,83,97,109,117,101,108,0,0,0,0,0,0,0,0,0,0,0,49,83,97,109,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 1. Samuel
 db 50,46,32,83,97,109,117,101,108,0,0,0,0,0,0,0,0,0,0,0,50,83,97,109,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 2. Samuel
 db 49,46,32,75,154,110,105,103,101,0,0,0,0,0,0,0,0,0,0,0,49,75,154,110,0,0,0,0,0,0,49,75,111,101,110,0,0,0,0,0 ; 1. Könige
 db 50,46,32,75,154,110,105,103,101,0,0,0,0,0,0,0,0,0,0,0,50,75,154,110,0,0,0,0,0,0,50,75,111,101,110,0,0,0,0,0 ; 2. Könige
 db 49,46,32,67,104,114,111,110,105,107,0,0,0,0,0,0,0,0,0,0,49,67,104,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 1. Chronik
 db 50,46,32,67,104,114,111,110,105,107,0,0,0,0,0,0,0,0,0,0,50,67,104,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 2. Chronik
 db 69,115,114,97,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,69,115,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Esra
 db 78,101,104,101,109,105,97,0,0,0,0,0,0,0,0,0,0,0,0,0,78,101,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Nehemia
 db 69,115,116,101,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,69,115,116,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Ester
 db 72,105,111,98,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,72,105,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Hiob
 db 80,115,97,108,109,101,110,0,0,0,0,0,0,0,0,0,0,0,0,0,80,115,0,0,0,0,0,0,0,0,80,115,97,108,109,0,0,0,0,0 ; Psalmen
 db 83,112,114,159,99,104,101,0,0,0,0,0,0,0,0,0,0,0,0,0,83,112,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Sprüche
 db 80,114,101,100,105,103,101,114,0,0,0,0,0,0,0,0,0,0,0,0,80,114,101,100,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Prediger
 db 72,111,104,101,115,32,76,105,101,100,0,0,0,0,0,0,0,0,0,0,72,108,100,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Hohes Lied
 db 74,101,115,97,106,97,0,0,0,0,0,0,0,0,0,0,0,0,0,0,74,101,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Jesaja
 db 74,101,114,101,109,105,97,0,0,0,0,0,0,0,0,0,0,0,0,0,74,101,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Jeremia
 db 75,108,97,103,101,108,105,101,100,101,114,0,0,0,0,0,0,0,0,0,75,108,103,108,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Klagelieder
 db 72,101,115,101,107,105,101,108,0,0,0,0,0,0,0,0,0,0,0,0,72,101,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Hesekiel
 db 68,97,110,105,101,108,0,0,0,0,0,0,0,0,0,0,0,0,0,0,68,97,110,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Daniel
 db 72,111,115,101,97,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,72,111,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Hosea
 db 74,111,101,108,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,74,111,101,108,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Joel
 db 65,109,111,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,65,109,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Amos
 db 79,98,97,100,106,97,0,0,0,0,0,0,0,0,0,0,0,0,0,0,79,98,100,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Obadja
 db 74,111,110,97,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,74,111,110,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Jona
 db 77,105,99,104,97,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,77,105,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Micha
 db 78,97,104,117,109,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,78,97,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Nahum
 db 72,97,98,97,107,117,107,0,0,0,0,0,0,0,0,0,0,0,0,0,72,97,98,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Habakuk
 db 90,101,102,97,110,106,97,0,0,0,0,0,0,0,0,0,0,0,0,0,90,101,102,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Zefanja
 db 72,97,103,103,97,105,0,0,0,0,0,0,0,0,0,0,0,0,0,0,72,97,103,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Haggai
 db 83,97,99,104,97,114,106,97,0,0,0,0,0,0,0,0,0,0,0,0,83,97,99,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Sacharja
 db 77,97,108,101,97,99,104,105,0,0,0,0,0,0,0,0,0,0,0,0,77,97,108,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Maleachi
 db 77,97,116,116,104,138,117,115,0,0,0,0,0,0,0,0,0,0,0,0,77,116,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Matthäus
 db 77,97,114,107,117,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,77,107,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Markus
 db 76,117,107,97,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,76,107,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Lukas
 db 74,111,104,97,110,110,101,115,0,0,0,0,0,0,0,0,0,0,0,0,74,111,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Johannes
 db 65,112,111,115,116,101,108,103,101,115,99,104,105,99,104,116,101,0,0,0,65,112,103,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Apostelgeschichte
 db 82,154,109,101,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,82,154,109,0,0,0,0,0,0,0,82,111,101,109,0,0,0,0,0,0 ; Römer
 db 49,46,32,75,111,114,105,110,116,104,101,114,0,0,0,0,0,0,0,0,49,75,111,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 1. Korinther
 db 50,46,32,75,111,114,105,110,116,104,101,114,0,0,0,0,0,0,0,0,50,75,111,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 2. Korinther
 db 71,97,108,97,116,101,114,0,0,0,0,0,0,0,0,0,0,0,0,0,71,97,108,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Galater
 db 69,112,104,101,115,101,114,0,0,0,0,0,0,0,0,0,0,0,0,0,69,112,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Epheser
 db 80,104,105,108,105,112,112,101,114,0,0,0,0,0,0,0,0,0,0,0,80,104,105,108,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Philipper
 db 75,111,108,111,115,115,101,114,0,0,0,0,0,0,0,0,0,0,0,0,75,111,108,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Kolosser
 db 49,46,32,84,104,101,115,115,97,108,111,110,105,99,104,101,114,0,0,0,49,84,104,101,115,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 1. Thessalonicher
 db 50,46,32,84,104,101,115,115,97,108,111,110,105,99,104,101,114,0,0,0,50,84,104,101,115,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 2. Thessalonicher
 db 49,46,32,84,105,109,111,116,104,101,117,115,0,0,0,0,0,0,0,0,49,84,105,109,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 1. Timotheus
 db 50,46,32,84,105,109,111,116,104,101,117,115,0,0,0,0,0,0,0,0,50,84,105,109,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 2. Timotheus
 db 84,105,116,117,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,84,105,116,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Titus
 db 80,104,105,108,101,109,111,110,0,0,0,0,0,0,0,0,0,0,0,0,80,104,108,109,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Philemon
 db 72,101,98,114,138,101,114,0,0,0,0,0,0,0,0,0,0,0,0,0,72,101,98,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Hebräer
 db 74,97,107,111,98,117,115,0,0,0,0,0,0,0,0,0,0,0,0,0,74,97,107,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Jakobus
 db 49,46,32,80,101,116,114,117,115,0,0,0,0,0,0,0,0,0,0,0,49,80,101,116,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 1. Petrus
 db 50,46,32,80,101,116,114,117,115,0,0,0,0,0,0,0,0,0,0,0,50,80,101,116,114,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 2. Petrus
 db 49,46,32,74,111,104,97,110,110,101,115,0,0,0,0,0,0,0,0,0,49,74,111,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 1. Johannes
 db 50,46,32,74,111,104,97,110,110,101,115,0,0,0,0,0,0,0,0,0,50,74,111,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 2. Johannes
 db 51,46,32,74,111,104,97,110,110,101,115,0,0,0,0,0,0,0,0,0,51,74,111,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; 3. Johannes
 db 74,117,100,97,115,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,74,117,100,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Judas
 db 79,102,102,101,110,98,97,114,117,110,103,0,0,0,0,0,0,0,0,0,79,102,102,98,0,0,0,0,0,0,79,102,102,0,0,0,0,0,0,0 ; Offenbarung
; Buchmetadaten fest im Codesegment: Kapitelzahl, erstes globales
; Kapitel. Parser/Navigation haengen damit weder an BIBEL.DAT
; noch an einem beweglichen Puffer.
book_meta:
 db 50,0,0,40,50,0,27,90,0,36,117,0,34,153,0,24,187,0
 db 21,211,0,4,232,0,31,236,0,24,11,1,22,35,1,25,57,1
 db 29,82,1,36,111,1,10,147,1,13,157,1,10,170,1,42,180,1
 db 150,222,1,31,116,2,12,147,2,8,159,2,66,167,2,52,233,2
 db 5,29,3,48,34,3,12,82,3,14,94,3,3,108,3,9,111,3
 db 1,120,3,4,121,3,7,125,3,3,132,3,3,135,3,3,138,3
 db 2,141,3,14,143,3,4,157,3,28,161,3,16,189,3,24,205,3
 db 21,229,3,28,250,3,16,22,4,16,38,4,13,54,4,6,67,4
 db 6,73,4,4,79,4,4,83,4,5,87,4,3,92,4,6,95,4
 db 4,101,4,3,105,4,1,108,4,13,109,4,5,122,4,5,127,4
 db 3,132,4,5,135,4,1,140,4,1,141,4,1,142,4,22,143,4
G1_FINISH
