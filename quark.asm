; quark-lisp --- a very tiny lisp
; Copyright © 2026 0xhenrique <unsubstantiate@proton.me>
;
; This file is part of quark-lisp.
;
; quark-lisp is free software; you can redistribute it and/or modify it
; under the terms of the GNU General Public License as published by
; the Free Software Foundation; either version 3 of the License, or (at
; your option) any later version.
;
; quark-lisp is distributed in the hope that it will be useful, but
; WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License
; along with quark-lisp.  If not, see <https://www.gnu.org/licenses/>.
;
; Credits: the language and the idea of a lisp in a boot sector come from
; SectorLISP, by Justine Tunney, Alain Greppin and contributors
; <https://github.com/jart/sectorlisp>. The evaluator is John McCarthy's.

; memory, everything at segment 07C0
;   0000  us. "NIL" sits at address 0, so NIL = 0
;   End   symbols, thrown away at every prompt
;   8190  stack going down and heap going up
;
; an atom is the address of its name and a cons has the top bit set
;
; di = heap, bp = end of symbols and dl = next char
; bx = 0 after PutChar
;
; @TODO: try it on a real PC
; @TODO: partition table because some BIOS need that to boot a USB stick

        cpu     8086
        bits    16
        org     0

; otherwise nasm quietly turns a long jcc into 5 bytes
%macro  j 2
        j%1     short %2
%endmacro

STACK   equ     8190h                   ; can't go below 8000h+kRead

; yes, the cpu runs these two strings at boot
NIL:    db      "NIL",0
T:      db      "T",0
        mov     ax,7C0h
        mov     ds,ax
        mov     es,ax
        mov     sp,STACK
        mov     ss,ax
Main:   mov     al,13
        call    PutChar
        xchg    ax,dx
        ; this was cwd / aaa / xchg ax,bp: PutChar leaves 0E0A in ax and aaa
        ; makes that 0F00, free symbol table! one byte shorter, and broken
        ; (unless the ram before it happens to be zero)
        mov     bp,End
        mov     di,sp
        call    Read
        call    Eval
        xchg    ax,si
        call    Print
        jmp     short Main

PrintList:
        mov     al,'('
.1:     push    word [si+2]
        mov     si,[si]
        call    PutObj
        mov     al,' '
        pop     si
        test    si,si
        j       s,.1
        j       z,.2
        mov     al,249                  ; the dot in (A . B)
        call    PutObj
.2:     mov     al,')' ^ 7              ; falls through the xor
PutLf:  xor     al,7                    ; cr -> lf
PutChar:
        mov     ah,0Eh
        push    bp                      ; the 1981 BIOS trashes bp when it
        xor     bx,bx                   ; scrolls. +2 bytes for that :/
        int     10h
        pop     bp
        cmp     al,13
        j       e,PutLf
        ret

DoPrint:
        lodsw
        xchg    ax,si
        dec     ax                      ; negative if there was an argument
        xchg    ax,cx
        j       s,Print
        ; XXX for a bare (PRINT) si is now "NI", as in the first half of NIL.
        ; prints whatever string is at 494E, normally nothing. sectorlisp does
        ; the same so I guess that's okay
        mov     al,13
PutObj: call    PutChar
Print:  test    si,si
        j       s,PrintList
        lodsb
        test    al,al
        j       nz,PutObj
Ret0:   ret

Read:
        push    di
        mov     di,bp
.next:  xor     ax,ax
        int     16h
        call    PutChar
        xchg    ax,dx
        cmp     al,' '
        j       be,.next
        stosb
        cmp     al,'('
        j       b,.end                  ; !"#$%&' are one char symbols
        cmp     al,')'+1
        j       b,.paren
        cmp     dl,')'
        j       a,.next
.end:   xchg    ax,bx
        stosb
        ; look for the same name from address 0 up, code included. worst case
        ; it finds itself
        ; TODO give the space back when it was a duplicate. long lists eat the
        ; table for no reason
        push    bp
        xchg    bp,di
        mov     si,ax
        jmp     short .same
.find:  mov     si,ax                   ; start at the 0 before the name, or
        inc     ax                      ; AR would match the end of CAR
        pop     di
        push    di
        dec     di
.same:  cmpsb                           ; repe cmpsb doesn't save anything here
        j       ne,.find
        cmp     di,bp
        j       ne,.same
        pop     si
        pop     di
        ret
.paren: pop     di
        j       p,EndList
GetList:
        call    Read
        push    ax
        call    GetList
        jmp     short Cons

DoEq:   sub     ax,[si]
        j       e,True
DoAtom: xchg    ax,cx
        inc     si
        j       s,Ret0
True:   mov     al,T
        ret

EndList:                                ; ')' returns from GetList
        pop     si
        xchg    ax,bx
        ret

; flags are still from the cmp with kRead. see the names at the bottom
Builtin:
        j       e,Read
        j       p,DoPrint
        cmp     al,(kCdr - NIL) & 255
        lodsw
        mov     si,[si]
        j       a,Above
        xchg    ax,si
        j       np,Car
        j       ne,DoAtom
        lodsw
Car:    lodsw
        ret

; variables are on the stack as name-1, value. just walk up until it shows up
; (it's in the middle of the builtins because Walk can't reach Cons otherwise)
Assoc:  push    di
        mov     di,sp
.1:     scasw
        j       ne,.1                   ; get rid of unbound variable?
        mov     ax,[di]
        pop     di
Ret1:   ret

Above:  j       p,DoEq
        push    ax
        lodsw
Cons:   pop     si                      ; cons(pushed, ax)
        xchg    ax,si
        push    di
        stosw
        xchg    ax,si
        stosw
        pop     si
RetSi:  xchg    ax,si
        ret

Resolve:
        call    Eval
Apply:                                  ; ax = function, si = args
        cmp     ax,kRead
        j       be,Builtin
        j       ns,Resolve
        xchg    ax,si
        xchg    ax,bx
        lodsw
        mov     si,[si]
        lodsw
        mov     si,[si]
        xchg    ax,cx
Bind:                                   ; cx = params, bx = args, si = body
        jcxz    EvCar
        xchg    cx,si
        push    word [bx]
        mov     bx,[bx+2]
        lodsw
        dec     ax
        push    ax
        lodsw
        xchg    ax,cx
        xchg    ax,si
        call    Bind
        pop     si
        pop     si
        ret

; TODO hangs when no clause is true. test si,si / jz RetSi right here fixes it,
; but that would add 4 bytes
Evcon:
        lodsw
        push    word [si]
        xchg    ax,si
        lodsw
        push    word [si]
        call    Eval
        xchg    ax,cx
        pop     ax
        pop     si
        jcxz    Evcon
        xchg    ax,si
EvCar:  lodsw
Eval:
        dec     ax
        j       ns,Assoc
        inc     ax
        j       z,Ret1
        xchg    ax,si
        lodsw
        mov     si,[si]
        cmp     ax,kCond
        j       b,Car                   ; QUOTE
        j       e,Evcon
        push    di
        push    ax
        xor     cx,cx
        call    Walk
        xchg    ax,si
        pop     ax
        call    Apply
        ; gc: everything since the push di is garbage, except the result. copy
        ; that to the top of the heap, then copy the copy back down. it's double
        ; work but no pointers to fix up
        pop     cx
        push    cx
        dec     cx
        call    Elem
        pop     di

; evaluates the args if cx = 0, otherwise it's the gc copying down to cx+1.
; turns out they're the same loop
; @TODO: GetList is almost this loop too, might be worth merging them
Elem:   jcxz    Eval
        xchg    ax,si
Walk:
        cmp     si,cx
        j       be,RetSi
        lodsw
        push    word [si]
        push    cx
        call    Elem
        pop     cx
        pop     si
        push    ax
        call    Walk
        jmp     short Cons

; DON'T TOUCH THE ORDER. Builtin tells these apart by the parity of the distance
; to READ and to CDR, and this is the only order of the middle six that works.
; adding or renaming one also breaks it
;
; also tried das, daa and aaa after the cmp to squeeze more out of the flags.
; went through every order by brute force, nothing
;
; they also can't go up there with NIL and T since running them as code writes all
; over the ram
        db      0
        db      "QUOTE",0
kCond:  db      "COND",0
        db      "CAR",0
        db      "ATOM",0
        db      "PRINT",0
kCdr:   db      "CDR",0
        db      "CONS",0
        db      "EQ",0
kRead:  db      "READ",0
End:

%assign size End-NIL
%warning size bytes

        times   510-($-$$) db 0
        dw      0AA55h
