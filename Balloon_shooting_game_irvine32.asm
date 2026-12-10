; ============================================================
;  BALLOON SHOOTING GAME  (32-bit MASM, Irvine32 library)
;  Build: Visual Studio + MASM, project set up for Irvine32
;         (links Irvine32.lib, kernel32.lib, user32.lib)
;
;  Controls : UP / DOWN = move player, SPACE = shoot,
;             ENTER = start / restart, ESC = quit
;  Rule     : 9 missed balloons = game over
; ============================================================
INCLUDE Irvine32.inc

; ---------------- constants ----------------
MAX_MISSES     = 9
PLAYER_X       = 0            ; player always stands in column 0
MIN_ROW        = 1            ; row 0 is the score line
MAX_ROW        = 24
ARROW_RANGE    = 40           ; arrow disappears after this column
ARROW_DELAY    = 30           ; ms between arrow steps    (timer-based)
BALLOON_DELAY  = 250          ; ms between balloon steps  (timer-based)
BALLOON_X_MIN  = 8
BALLOON_X_SPAN = 30           ; balloon column = 8 .. 37

BLANK          = 32
PLAYER_CH      = '}'
ARROW_CH       = '>'
BALLOON_CH     = 'O'

VK_SPACE       = 20h          ; virtual-key codes returned by ReadKey in DX
VK_UP          = 26h
VK_DOWN        = 28h
KEY_ENTER      = 0Dh
KEY_ESC        = 1Bh

; Draw one character at (col,row) in a colour -> screen manipulation
DrawObj MACRO xVar, yVar, glyph, clr
    mov  dl, xVar
    mov  dh, yVar
    mov  al, glyph
    mov  bl, clr
    call PutCell
ENDM

.data
; ---------------- game state (memory variables) ----------------
playerY         BYTE  12
arrowX          BYTE  0
arrowY          BYTE  0
arrowActive     BYTE  0               ; 0 = ready to shoot, 1 = in flight
balloonX        BYTE  20
balloonY        BYTE  24
hits            DWORD 0
misses          DWORD 0
lastArrowTick   DWORD 0
lastBalloonTick DWORD 0

; ---------------- strings ----------------
menuStr   BYTE 0Dh,0Ah,0Dh,0Ah,0Dh,0Ah
          BYTE "                ====================================================",0Dh,0Ah
          BYTE "               ||                                                  ||",0Dh,0Ah
          BYTE "               ||       *    BALLOON SHOOTING GAME      *          ||",0Dh,0Ah
          BYTE "               ||                                                  ||",0Dh,0Ah
          BYTE "               ||--------------------------------------------------||",0Dh,0Ah
          BYTE "               ||                                                  ||",0Dh,0Ah
          BYTE "               ||     USE UP AND DOWN KEY TO MOVE PLAYER           ||",0Dh,0Ah
          BYTE "               ||          AND SPACE BUTTON TO SHOOT               ||",0Dh,0Ah
          BYTE "               ||                                                  ||",0Dh,0Ah
          BYTE "               ||            PRESS ENTER TO START                  ||",0Dh,0Ah
          BYTE "               ||            PRESS ESC TO QUIT                     ||",0Dh,0Ah
          BYTE "                ====================================================",0Dh,0Ah,0

overStr   BYTE 0Dh,0Ah,0Dh,0Ah,0Dh,0Ah
          BYTE "                             |---------------|",0Dh,0Ah
          BYTE "                             |     SCORE     |",0Dh,0Ah
          BYTE "                             |_______________|",0Dh,0Ah,0Dh,0Ah
          BYTE "                              HITS   : ",0

missStr   BYTE 0Dh,0Ah
          BYTE "                              MISSES : ",0

againStr  BYTE 0Dh,0Ah,0Dh,0Ah,0Dh,0Ah
          BYTE "                                GAME OVER",0Dh,0Ah
          BYTE "                   PRESS ENTER TO START AGAIN, ESC TO QUIT",0

hitsLabel BYTE "HITS: ",0
missLabel BYTE "    MISSES: ",0
maxLabel  BYTE " / 9    ",0

.code
; ============================================================
main PROC
    call Randomize                  ; seed the random generator

ShowMenu:
    call Clrscr
    mov  eax, white
    call SetTextColor
    mov  edx, OFFSET menuStr
    call WriteString

WaitStart:                          ; wait for ENTER (or ESC)
    call ReadChar
    cmp  al, KEY_ESC
    je   QuitGame
    cmp  al, KEY_ENTER
    jne  WaitStart

    ; ---------- new game ----------
    call ResetGame
    call Clrscr
    call DrawScore
    call SpawnBalloon

; ---------------- main game loop ----------------
GameLoop:
    call ProcessInput               ; keyboard

    ; --- arrow moves every ARROW_DELAY ms ---
    call GetMseconds
    mov  ebx, eax
    sub  eax, lastArrowTick
    cmp  eax, ARROW_DELAY
    jb   SkipArrow
    mov  lastArrowTick, ebx
    call MoveArrow
SkipArrow:

    ; --- balloon moves every BALLOON_DELAY ms ---
    call GetMseconds
    mov  ebx, eax
    sub  eax, lastBalloonTick
    cmp  eax, BALLOON_DELAY
    jb   SkipBalloon
    mov  lastBalloonTick, ebx
    call MoveBalloon
SkipBalloon:

    call CheckCollision
    DrawObj PLAYER_X, playerY, PLAYER_CH, lightRed

    cmp  misses, MAX_MISSES         ; too many misses?
    jae  GameOver

    mov  eax, 10                    ; small pause so the loop is not a busy-spin
    call Delay
    jmp  GameLoop

; ---------------- game over ----------------
GameOver:
    call Clrscr
    mov  eax, lightRed
    call SetTextColor
    mov  edx, OFFSET overStr
    call WriteString
    mov  eax, hits
    call WriteDec
    mov  edx, OFFSET missStr
    call WriteString
    mov  eax, misses
    call WriteDec
    mov  edx, OFFSET againStr
    call WriteString

WaitRestart:
    call ReadChar
    cmp  al, KEY_ESC
    je   QuitGame
    cmp  al, KEY_ENTER
    jne  WaitRestart

    call ResetGame
    call Clrscr
    call DrawScore
    call SpawnBalloon
    jmp  GameLoop

QuitGame:
    call Clrscr
    exit
main ENDP

; ============================================================
; ResetGame: restore all state variables and restart the timers
; ============================================================
ResetGame PROC
    mov  hits, 0
    mov  misses, 0
    mov  playerY, 12
    mov  arrowActive, 0
    call GetMseconds
    mov  lastArrowTick, eax
    mov  lastBalloonTick, eax
    ret
ResetGame ENDP

; ============================================================
; ProcessInput: non-blocking keyboard read (ReadKey sets ZF if no key)
;   returns DX = virtual-key code for special keys
; ============================================================
ProcessInput PROC
    call ReadKey
    jz   InputDone                  ; no key waiting
    cmp  dx, VK_UP
    je   KeyUp
    cmp  dx, VK_DOWN
    je   KeyDown
    cmp  dx, VK_SPACE
    je   KeySpace
    jmp  InputDone

KeyUp:
    cmp  playerY, MIN_ROW           ; stay inside the screen
    jbe  InputDone
    DrawObj PLAYER_X, playerY, BLANK, black    ; erase old position
    dec  playerY
    jmp  InputDone

KeyDown:
    cmp  playerY, MAX_ROW
    jae  InputDone
    DrawObj PLAYER_X, playerY, BLANK, black
    inc  playerY
    jmp  InputDone

KeySpace:
    cmp  arrowActive, 0             ; only one arrow at a time
    jne  InputDone
    mov  arrowActive, 1
    mov  arrowX, PLAYER_X + 1       ; arrow starts next to the player
    mov  al, playerY
    mov  arrowY, al

InputDone:
    ret
ProcessInput ENDP

; ============================================================
; MoveArrow: erase, step one column right, redraw (or remove)
; ============================================================
MoveArrow PROC
    cmp  arrowActive, 0
    je   ArrowDone
    DrawObj arrowX, arrowY, BLANK, black
    inc  arrowX
    cmp  arrowX, ARROW_RANGE        ; out of range -> arrow is ready again
    jbe  ArrowDraw
    mov  arrowActive, 0
    jmp  ArrowDone
ArrowDraw:
    DrawObj arrowX, arrowY, ARROW_CH, lightCyan
ArrowDone:
    ret
MoveArrow ENDP

; ============================================================
; MoveBalloon: erase, step one row up, redraw (or count a miss)
; ============================================================
MoveBalloon PROC
    DrawObj balloonX, balloonY, BLANK, black
    dec  balloonY
    cmp  balloonY, 0                ; left the play area at the top
    jne  BalloonDraw
    inc  misses
    call DrawScore
    call SpawnBalloon
    ret
BalloonDraw:
    DrawObj balloonX, balloonY, BALLOON_CH, lightMagenta
    ret
MoveBalloon ENDP

; ============================================================
; CheckCollision: arrow cell == balloon cell  ->  HIT
; ============================================================
CheckCollision PROC
    cmp  arrowActive, 0
    je   CollDone
    mov  al, arrowX
    cmp  al, balloonX
    jne  CollDone
    mov  al, arrowY
    cmp  al, balloonY
    jne  CollDone

    mov  al, 7                      ; bell sound
    call WriteChar
    DrawObj arrowX, arrowY, BLANK, black       ; remove arrow + balloon
    mov  arrowActive, 0
    inc  hits
    call DrawScore
    call SpawnBalloon               ; new balloon at a random column
CollDone:
    ret
CheckCollision ENDP

; ============================================================
; SpawnBalloon: new balloon at the bottom, random column
; ============================================================
SpawnBalloon PROC
    mov  balloonY, MAX_ROW
    mov  eax, BALLOON_X_SPAN
    call RandomRange                ; EAX = 0 .. SPAN-1
    add  al, BALLOON_X_MIN
    mov  balloonX, al
    DrawObj balloonX, balloonY, BALLOON_CH, lightMagenta
    ret
SpawnBalloon ENDP

; ============================================================
; DrawScore: "HITS: n    MISSES: m / 9" on row 0
; ============================================================
DrawScore PROC
    mov  dx, 0
    call Gotoxy
    mov  eax, white
    call SetTextColor
    mov  edx, OFFSET hitsLabel
    call WriteString
    mov  eax, hits
    call WriteDec
    mov  edx, OFFSET missLabel
    call WriteString
    mov  eax, misses
    call WriteDec
    mov  edx, OFFSET maxLabel
    call WriteString
    ret
DrawScore ENDP

; ============================================================
; PutCell: write one character straight to the console
;   AL = character, BL = colour, DL = column, DH = row
; ============================================================
PutCell PROC
    push eax
    movzx eax, bl
    call SetTextColor
    call Gotoxy                     ; uses DH/DL
    pop  eax
    call WriteChar                  ; prints AL
    ret
PutCell ENDP

END main
