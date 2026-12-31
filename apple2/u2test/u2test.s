;
; U2TEST - throughput and integrity test for the (emulated) Uthernet II
;
; (c) 2026 Ed Anuff <ed@a2fpga.com>, MIT license (see the repository LICENSE)
;
; ProDOS 8 SYS program, plain NMOS 6502, 40 columns. Drives the WIZnet W5100
; of an Uthernet II in MACRAW mode on socket 0 (the only mode the A2FPGA
; coprocessor firmware implements) with a small stack of its own: ARP, a
; DHCP client and a UDP test protocol spoken with tools/u2test_server.py.
; Protocol and usage: README.md beside this file.
;
; Card access is absolute-addressed and patched for the slot at run time:
; indexed addressing would add a dummy read of the data port, and with
; auto-increment on that steps the W5100 address pointer twice.
;
        .setcpu "6502"

; ---------------------------------------------------------------------------
; ROM / system
; ---------------------------------------------------------------------------
COUT     = $FDED
CROUT    = $FD8E
PRBYTE   = $FDDA
HOME     = $FC58
GETLN1   = $FD6F
SETKBD   = $FE89
SETVID   = $FE93
TEXTINIT = $FB2F
KBD      = $C000
KBDSTRB  = $C010
MLI      = $BF00
INBUF    = $0200
PROGRESS = $07D0+34             ; last text line, columns 34-39

; ---------------------------------------------------------------------------
; W5100
; ---------------------------------------------------------------------------
W_BASE   = $C084                ; slot 0 placeholder; low byte patched
R_MR     = 0                    ; mode register
R_AH     = 1                    ; indirect address, high
R_AL     = 2                    ; indirect address, low
R_DR     = 3                    ; data (auto-increment)

S0_CR    = $0401
S0_SR    = $0403
S0_TX_WR = $0424
S0_RX_RSR = $0426
CR_T1    = 64                   ; x256 polls of Sn_CR before a command counts
                                ; as not acknowledged (0.7 s at 1 MHz)
CR_T2    = 255                  ; x256 polls, twice, of watching it after that
CR_TRIES = 4                    ; times a command is issued before giving up
S0_RX_RD = $0428

; test protocol message types
T_START  = $01
T_DATA   = $02
T_REQ    = $03
T_DONE   = $04
T_STARTA = $81
T_ACK    = $82
T_SDATA  = $83
T_RESULT = $84

MY_PORT  = $A2F5                ; UDP source port
MAXRETRY = 5
TMO_MSG  = 26000                ; rx polls: about 2 s at 1 MHz
TMO_ARP  = 13000
TMO_DHCP = 52000
RESLEN   = 24                   ; RESULT body bytes

; ---------------------------------------------------------------------------
; zero page (the monitor uses $20-$4F; Applesoft is not running)
; ---------------------------------------------------------------------------
ptr      = $60
ptr2     = $62
key      = $64
lim      = $65
page     = $66
cnt      = $67
tmo      = $68                  ; 2
endp     = $6A                  ; 2
diff     = $6C
crt      = $6D                  ; 2: Sn_CR poll counter. Its own: the message
                                ; waits count in tmo across commands.

; ---------------------------------------------------------------------------
; macros
; ---------------------------------------------------------------------------
.macro  WFIX                    ; record the operand just assembled
:                               ; (anonymous: keeps @-label scopes intact;
        .pushseg                ;  never branch :+ / :- across a W_ macro)
        .segment "FIXUPS"
        .word :- - 2
        .popseg
.endmacro
.macro  W_LDA reg
        lda W_BASE+reg
        WFIX
.endmacro
.macro  W_STA reg
        sta W_BASE+reg
        WFIX
.endmacro
.macro  W_STX reg
        stx W_BASE+reg
        WFIX
.endmacro
.macro  W_EOR reg
        eor W_BASE+reg
        WFIX
.endmacro

.macro  PRINT a1, a2, a3, a4
        jsr prinl
        .byte a1
        .ifnblank a2
        .byte a2
        .endif
        .ifnblank a3
        .byte a3
        .endif
        .ifnblank a4
        .byte a4
        .endif
        .byte 0
.endmacro

.macro  MOV32 dst, src
        lda src
        sta dst
        lda src+1
        sta dst+1
        lda src+2
        sta dst+2
        lda src+3
        sta dst+3
.endmacro
.macro  MOV16 dst, src
        lda src
        sta dst
        lda src+1
        sta dst+1
.endmacro
.macro  INC16 v
        inc v
        bne *+5                 ; v is always absolute-addressed
        inc v+1
.endmacro
.macro  LDAX16 v                ; A = low, X = high
        lda v
        ldx v+1
.endmacro

; message header fields inside the transmit / receive header buffers
h_magic  = pkt+42
h_type   = pkt+44
h_b3     = pkt+45
h_off    = pkt+46
h_len    = pkt+50
h_aux    = pkt+52
r_magic  = rxb+42
r_type   = rxb+44
r_b3     = rxb+45
r_off    = rxb+46
r_len    = rxb+50
r_aux    = rxb+52

        .import __FIXUPS_LOAD__, __FIXUPS_SIZE__
        .import __BSS_RUN__, __BSS_SIZE__

; ===========================================================================
        .segment "CODE"
; ===========================================================================
start:  cld
        ldx #$FF
        txs
        jsr SETKBD
        jsr SETVID
        jsr TEXTINIT
        jsr HOME
        ; clear BSS (a SYS file carries no BSS)
        lda #<__BSS_RUN__
        sta ptr
        lda #>__BSS_RUN__
        sta ptr+1
        ldx #>__BSS_SIZE__
        inx
        ldy #0
        tya
@z:     sta (ptr),y
        iny
        bne @z
        inc ptr+1
        dex
        bne @z

        PRINT "A2FPGA UTHERNET II TEST 1.0", 13
        PRINT "MACRAW + UDP, SERVER: U2TEST_SERVER.PY", 13, 13

; ---- slot -----------------------------------------------------------------
ask_slot:
        PRINT "SLOT (1-7) ["
        lda slot
        ora #$B0
        jsr COUT
        PRINT "]: "
        jsr getline
        beq @use
        lda INBUF
        and #$7F
        sec
        sbc #'0'
        beq ask_slot
        cmp #8
        bcs ask_slot
        sta slot
@use:   jsr patch_slot
        jsr card_init
        bcc @found
        PRINT "NO UTHERNET II IN THAT SLOT", 13
        jmp ask_slot
@found: PRINT "MAC "
        ldx #0
@m:     lda mymac,x
        jsr PRBYTE
        inx
        cpx #6
        beq @md
        lda #':'|$80
        jsr COUT
        jmp @m                  ; (COUT promises no flags)
@md:    jsr CROUT

; ---- address --------------------------------------------------------------
ask_ip: PRINT "IP ADDRESS (RETURN=DHCP): "
        jsr getline
        bne @static
        PRINT "DHCP..."
        jsr dhcp
        bcs :+
        jmp @got
:       PRINT " NO ANSWER", 13
        jmp ask_ip
@static:
        ldy #0
        ldx #myip-ipvars
        jsr parse_ip
        bcs ask_ip
@mask:  PRINT "NETMASK [255.255.255.0]: "
        jsr getline
        bne @pm
        lda #255
        sta mask
        sta mask+1
        sta mask+2
        lda #0
        sta mask+3
        beq @gw
@pm:    ldy #0
        ldx #mask-ipvars
        jsr parse_ip
        bcs @mask
@gw:    PRINT "GATEWAY (RETURN=NONE): "
        jsr getline
        bne @pg
        lda #0
        sta gw
        sta gw+1
        sta gw+2
        sta gw+3
        beq @shown
@pg:    ldy #0
        ldx #gw-ipvars
        jsr parse_ip
        bcs @gw
        bcc @shown
@got:   jsr CROUT
@shown: PRINT "IP "
        ldx #myip-ipvars
        jsr print_ip
        PRINT " GW "
        ldx #gw-ipvars
        jsr print_ip
        jsr CROUT

        jsr ask_host

; ---- menu -----------------------------------------------------------------
menu:   jsr CROUT
        PRINT "1 SEND     APPLE TO SERVER", 13
        PRINT "2 RECEIVE  SERVER TO APPLE", 13
        PRINT "3 BOTH     4 LOOP BOTH UNTIL A KEY", 13
        PRINT "K KB="
        LDAX16 kb
        jsr print_dec16
        PRINT "  P PAYLOAD="
        LDAX16 psize
        jsr print_dec16
        PRINT "  B BURST="
        lda burst
        ldx #0
        jsr print_dec16
        jsr CROUT
        PRINT "H HOST "
        ldx #srvip-ipvars
        jsr print_ip
        lda #':'|$80
        jsr COUT
        lda srvport+1           ; stored in network order
        ldx srvport
        jsr print_dec16
        PRINT "   Q QUIT", 13
        PRINT "D STALL WATCH="
        lda diag
        beq :+
        PRINT "ON"
        jmp @pr
:       PRINT "OFF"
@pr:    PRINT 13, ">"
@key:   jsr rx_idle             ; keep answering ARP while idle
        lda KBD
        bpl @key
        bit KBDSTRB
        and #$7F
        cmp #$60
        bcc :+
        and #$5F                ; fold lower case
:       pha
        ora #$80
        jsr COUT
        jsr CROUT
        pla
        cmp #'1'
        bne :+
        jsr prepare
        bcs @m
        jsr send_test
        jmp menu
:       cmp #'2'
        bne :+
        jsr prepare
        bcs @m
        jsr recv_test
        jmp menu
:       cmp #'3'
        bne :+
        jsr prepare
        bcs @m
        jsr send_test
        jsr recv_test
        jmp menu
:       cmp #'4'
        bne :+
        jsr loop_test
        jmp menu
:       cmp #'K'
        bne :+
        jsr ask_kb
        jmp menu
:       cmp #'P'
        bne :+
        jsr ask_psize
        jmp menu
:       cmp #'B'
        bne :+
        jsr ask_burst
        jmp menu
:       cmp #'H'
        bne :+
        jsr ask_host
        jmp menu
:       cmp #'D'
        bne :+
        lda diag
        eor #1
        sta diag
        jmp menu
:       cmp #'Q'
        beq quit
@m:     jmp menu

quit:   lda #$10                ; CLOSE
        jsr w_cmd
        jsr MLI
        .byte $65
        .addr quitparm
        brk

; ---------------------------------------------------------------------------
; settings prompts
; ---------------------------------------------------------------------------
ask_host:
        PRINT "SERVER IP: "
        jsr getline
        bne @p
        lda srvip               ; RETURN keeps a host already set
        beq ask_host
        bne @port
@p:     ldy #0
        ldx #srvip-ipvars
        jsr parse_ip
        bcs ask_host
@port:  PRINT "PORT ["
        lda srvport+1
        ldx srvport
        jsr print_dec16
        PRINT "]: "
        jsr getline
        beq @done
        ldy #0
        jsr parse_dec
        bcs @port
        lda num
        sta srvport+1
        lda num+1
        sta srvport
@done:  lda #0
        sta arp_ok
        rts

ask_kb: PRINT "KILOBYTES PER TEST (1-65535): "
        jsr getline
        beq @r
        ldy #0
        jsr parse_dec
        bcs ask_kb
        lda num
        ora num+1
        beq ask_kb
        MOV16 kb, num
@r:     rts

ask_psize:
        PRINT "PAYLOAD BYTES (1-1460): "
        jsr getline
        beq @r
        ldy #0
        jsr parse_dec
        bcs ask_psize
        lda num
        ora num+1
        beq ask_psize
        lda num                 ; <= 1460 ($05B4)
        cmp #<1461
        lda num+1
        sbc #>1461
        bcs ask_psize
        MOV16 psize, num
        jsr clamp_burst
@r:     rts

ask_burst:
        PRINT "DATAGRAMS PER BURST (1-7): "
        jsr getline
        beq @r
        ldy #0
        jsr parse_dec
        bcs ask_burst
        lda num+1
        bne ask_burst
        lda num
        beq ask_burst
        cmp #8
        bcs ask_burst
        sta burst
        jsr clamp_burst
@r:     rts

; keep burst * (payload + 56) below the 8 KB receive ring
clamp_burst:
@again: lda #0
        sta num
        sta num+1
        ldx burst
@mul:   clc
        lda num
        adc psize
        sta num
        lda num+1
        adc psize+1
        sta num+1
        clc
        lda num
        adc #56
        sta num
        bcc :+
        inc num+1
:       dex
        bne @mul
        lda num+1
        cmp #$1F                ; < $1F00 = 7936
        bcc @ok
        dec burst
        bne @again
        inc burst
@ok:    rts

; ---------------------------------------------------------------------------
; loop mode: send + receive until a key, with running totals
; ---------------------------------------------------------------------------
loop_test:
        jsr prepare
        bcc :+
        rts
:       lda #0
        ldx #lt_end-lt_begin-1
@c:     sta lt_begin,x
        dex
        bpl @c
@pass:  INC16 lt_pass
        jsr send_test
        jsr lt_add
        lda status
        cmp #2
        beq @stop
        jsr recv_test
        jsr lt_add
        PRINT "PASS "
        LDAX16 lt_pass
        jsr print_dec16
        PRINT " DATA ERR "
        MOV32 num, lt_err
        lda #0
        jsr print_dec32
        PRINT " OTHER "
        LDAX16 lt_other
        jsr print_dec16
        PRINT " FAIL "
        LDAX16 lt_fail
        jsr print_dec16
        jsr CROUT
        lda status
        cmp #2
        beq @stop
        lda KBD
        bmi :+
        jmp @pass
:       bit KBDSTRB
@stop:  PRINT "LOOP STOPPED AFTER "
        LDAX16 lt_pass
        jsr print_dec16
        PRINT " PASSES", 13
        rts

lt_add: clc
        lda lt_err
        adc errcnt
        sta lt_err
        lda lt_err+1
        adc errcnt+1
        sta lt_err+1
        lda lt_err+2
        adc errcnt+2
        sta lt_err+2
        lda lt_err+3
        adc errcnt+3
        sta lt_err+3
        jsr sum_other
        clc
        lda lt_other
        adc num
        sta lt_other
        lda lt_other+1
        adc num+1
        sta lt_other+1
        lda status
        cmp #1
        bne @r
        INC16 lt_fail
@r:     rts

; num (16 bit) = sum of the non-data event counters of the last test
sum_other:
        lda #0
        sta num
        sta num+1
        ldx #0
@l:     clc
        lda num
        adc counters,x
        sta num
        lda num+1
        adc counters+1,x
        sta num+1
        inx
        inx
        cpx #counters_end-counters
        bne @l
        rts

; ---------------------------------------------------------------------------
; prepare: total bytes, next-hop MAC. C set if the server does not answer ARP
; ---------------------------------------------------------------------------
prepare:
        lda #0                  ; total = kb * 1024
        sta total
        lda kb
        asl
        sta total+1
        lda kb+1
        rol
        sta total+2
        lda #0
        rol
        sta total+3
        asl total+1
        rol total+2
        rol total+3
        lda arp_ok
        bne @ok
        jsr resolve
        bcc @ok
        PRINT "NO ARP ANSWER FROM SERVER/GATEWAY", 13
        sec
        rts
@ok:    clc
        rts

; ---------------------------------------------------------------------------
; send test: Apple -> server, go-back-N in bursts, server verifies and times
; ---------------------------------------------------------------------------
send_test:
        lda #1
        jsr start_session
        bcc @loop
        jmp test_fail
@loop:  jsr at_end
        bne :+
        jmp finish
:       jsr key_abort
        bcc :+
        jmp test_abort
:       MOV32 bstart, pos
        inc bid
        lda burst
        sta bleft
@d:     jsr calc_len
        lda #T_DATA
        sta h_type
        lda bid
        sta h_b3
        MOV32 h_off, pos
        MOV32 poff, pos
        lda dlen
        sta h_len
        sta patlen
        lda dlen+1
        sta h_len+1
        sta patlen+1
        jsr add_pos
        dec bleft
        beq @req
        jsr at_end
        beq @req
        ldx #0
        beq @noreq
@req:   ldx #1                  ; last of the burst: ask for an ACK
@noreq: stx h_aux
        lda #0
        sta h_aux+1
        txa
        pha
        jsr udp_send
        pla
        beq @d
@w:     lda #T_ACK
        jsr wait_msg
        bcs @tmo
        lda r_b3
        cmp bid
        beq @ack
        jsr rx_commit           ; ACK of an earlier burst
        jmp @w
@ack:   jsr rx_commit
        ldx #3
@c:     lda r_off,x
        cmp pos,x
        bne @back
        dex
        bpl @c
        bmi @good
@back:  INC16 c_resent
        MOV32 pos, r_off
@good:  lda #0
        sta retry
        jsr progress
        jmp @loop
@tmo:   INC16 c_tmo
        inc retry
        lda retry
        cmp #MAXRETRY
        bcc :+
        jmp test_fail
:       MOV32 pos, bstart
        jmp @loop

; ---------------------------------------------------------------------------
; receive test: server -> Apple in requested bursts, verified at the port
; ---------------------------------------------------------------------------
recv_test:
        lda #2
        jsr start_session
        bcc @loop
        jmp test_fail
@loop:  jsr at_end
        bne :+
        jmp finish
:       jsr key_abort
        bcc :+
        jmp test_abort
:       inc bid
        lda #T_REQ
        sta h_type
        lda bid
        sta h_b3
        MOV32 h_off, pos
        MOV16 h_len, psize
        lda burst
        sta h_aux
        lda #0
        sta h_aux+1
        sta patlen
        sta patlen+1
        jsr udp_send
@w:     lda #T_SDATA
        jsr wait_msg
        bcc :+
        jmp @tmo
:       lda r_b3
        cmp bid
        beq @mine
        jsr rx_commit           ; datagram of an earlier burst
        jmp @w
@oosj:  jmp @oos
@mine:  ldx #3
@c:     lda r_off,x
        cmp pos,x
        bne @oosj
        dex
        bpl @c
        ; length must fit the frame and the largest payload
        lda r_len
        cmp #<1461
        lda r_len+1
        sbc #>1461
        bcs @badlen
        clc
        lda r_len
        adc #54
        sta num
        lda r_len+1
        adc #0
        sta num+1
        lda framelen
        cmp num
        lda framelen+1
        sbc num+1
        bcc @badlen
        MOV32 poff, pos
        MOV16 patlen, r_len
        MOV16 dlen, r_len
        jsr rx_verify
        jsr rx_commit
        jsr add_pos
        lda #0
        sta retry
        lda r_aux
        and #1
        bne @next
        jsr at_end
        beq @next
        jmp @w
@next:  jsr progress
        jmp @loop
@badlen:
        INC16 c_badfrm
        jmp @drop
@oos:   INC16 c_oos
@drop:  jsr rx_commit
        lda r_aux
        and #1
        bne :+
        jmp @w
:       jmp @again              ; end of a burst that made no progress
@tmo:   INC16 c_tmo
@again: inc retry
        lda retry
        cmp #MAXRETRY
        bcs :+
        jmp @loop
:       jmp test_fail

; ---------------------------------------------------------------------------
; common test pieces
; ---------------------------------------------------------------------------
; A = mode (1 send, 2 receive). C set when the server does not answer.
start_session:
        sta mode
        lda #0
        ldx #test_end-test_begin-1
@z:     sta test_begin,x
        dex
        bpl @z
        INC16 session
        jsr build_hdr
@try:   lda #T_START
        sta h_type
        lda mode
        sta h_b3
        MOV32 h_off, total
        MOV16 h_len, psize
        MOV16 h_aux, session
        lda #0
        sta patlen
        sta patlen+1
        jsr udp_send
@w:     lda #T_STARTA
        jsr wait_msg
        bcs @tmo
        jsr rx_commit
        lda r_aux
        cmp session
        bne @w
        lda r_aux+1
        cmp session+1
        bne @w
        lda #0
        sta retry
        clc
        rts
@tmo:   inc retry
        lda retry
        cmp #MAXRETRY
        bcc @try
        rts                     ; C set

; DONE / RESULT exchange, then the report
finish: lda #0
        sta retry
@try:   lda #T_DONE
        sta h_type
        lda mode
        sta h_b3
        MOV32 h_off, pos
        MOV16 h_aux, session
        lda #0
        sta patlen
        sta patlen+1
        lda errcnt+2            ; our bad-byte count, saturated, for the
        ora errcnt+3            ; server's log
        beq :+
        lda #$FF
        sta h_len
        sta h_len+1
        bne @tx
:       MOV16 h_len, errcnt
@tx:    jsr udp_send
@w:     lda #T_RESULT
        jsr wait_msg
        bcs @tmo
        lda r_aux
        cmp session
        bne @stale
        lda r_aux+1
        cmp session+1
        bne @stale
        lda framelen+1
        bne @body
        lda framelen
        cmp #54+RESLEN
        bcc @stale
@body:  ldx #0
@rd:    W_LDA R_DR
        sta resb,x
        inx
        cpx #RESLEN
        bne @rd
        jsr rx_commit
        jmp @have
@stale: jsr rx_commit
        jmp @w
@tmo:   inc retry
        lda retry
        cmp #MAXRETRY
        bcs :+
        jmp @try
:       jmp test_fail
@have:  lda mode
        cmp #1
        bne @rep
        ; send test: the server did the verifying
        MOV32 errcnt, res_mism
        MOV32 errofs, res_first
        lda res_exp
        sta errexp
        lda res_got
        sta errgot
        clc
        lda c_oos
        adc res_oos
        sta c_oos
        lda c_oos+1
        adc res_oos+1
        sta c_oos+1
@rep:   lda #0
        sta status
        jsr report_head
        MOV32 num, res_bytes
        lda #0
        jsr print_dec32
        PRINT " BYTES "
        MOV32 num, res_ms
        lda #3
        jsr print_dec32
        PRINT " S "
        MOV32 num, res_rate
        lda #1
        jsr print_dec32
        PRINT " KB/S", 13
        jmp report_errs

test_fail:
        lda #1
        sta status
        jsr report_head
        PRINT "FAILED: NO ANSWER AT "
        jmp tail_pos
test_abort:
        bit KBDSTRB
        lda #2
        sta status
        jsr report_head
        PRINT "STOPPED BY KEY AT "
tail_pos:
        MOV32 num, pos
        lda #0
        jsr print_dec32
        jsr CROUT
        ; fall into report_errs

report_errs:
        lda errcnt
        ora errcnt+1
        ora errcnt+2
        ora errcnt+3
        bne :+
        jmp @other
:       PRINT " DATA ERRORS "
        MOV32 num, errcnt
        lda #0
        jsr print_dec32
        PRINT " FIRST AT "
        MOV32 num, errofs
        lda #0
        jsr print_dec32
        jsr CROUT
        PRINT "  EXPECTED "
        lda errexp
        jsr PRBYTE
        PRINT " GOT "
        lda errgot
        jsr PRBYTE
        jsr CROUT
@other: jsr sum_other
        lda num
        ora num+1
        bne :+
        rts
:       PRINT " TIMEOUT "
        LDAX16 c_tmo
        jsr print_dec16
        PRINT " RESENT "
        LDAX16 c_resent
        jsr print_dec16
        PRINT " OUT-OF-SEQ "
        LDAX16 c_oos
        jsr print_dec16
        jsr CROUT
        PRINT " BAD-IP "
        LDAX16 c_badip
        jsr print_dec16
        PRINT " BAD-LEN "
        LDAX16 c_badfrm
        jsr print_dec16
        PRINT " DESYNC "
        LDAX16 c_desync
        jsr print_dec16
        PRINT " CARD "
        LDAX16 c_card
        jsr print_dec16
        jsr CROUT
        lda c_card
        ora c_card+1
        bne :+
        rts
:       PRINT "  LATE "
        LDAX16 d_late
        jsr print_dec16
        PRINT " REISSUED OK "
        LDAX16 d_rok
        jsr print_dec16
        jsr CROUT
        PRINT "  SEND DONE/LOST "
        LDAX16 d_sdone
        jsr print_dec16
        lda #'/'|$80
        jsr COUT
        LDAX16 d_slost
        jsr print_dec16
        jsr CROUT
        PRINT "  RECV STALE/OTHER "
        LDAX16 d_rstale
        jsr print_dec16
        lda #'/'|$80
        jsr COUT
        LDAX16 d_rother
        jsr print_dec16
        jsr CROUT
@r:     rts

report_head:
        lda mode
        cmp #1
        bne @r
        PRINT "SEND "
        rts
@r:     PRINT "RECV "
        rts

; Z set when pos == total
at_end: ldx #3
@c:     lda pos,x
        cmp total,x
        bne @r
        dex
        bpl @c
        lda #0
@r:     rts

; dlen = min(psize, total - pos)
calc_len:
        sec
        lda total
        sbc pos
        sta num
        lda total+1
        sbc pos+1
        sta num+1
        lda total+2
        sbc pos+2
        sta num+2
        lda total+3
        sbc pos+3
        ora num+2
        bne @full
        lda num
        cmp psize
        lda num+1
        sbc psize+1
        bcs @full
        MOV16 dlen, num
        rts
@full:  MOV16 dlen, psize
        rts

; pos += dlen
add_pos:
        clc
        lda pos
        adc dlen
        sta pos
        lda pos+1
        adc dlen+1
        sta pos+1
        bcc @r
        inc pos+2
        bne @r
        inc pos+3
@r:     rts

; C set when a key is waiting
key_abort:
        lda KBD
        asl
        rts

; byte position as six hex digits at the bottom right of the screen
progress:
        ldx #0
        ldy #2
@l:     lda pos,y
        lsr
        lsr
        lsr
        lsr
        jsr @dig
        lda pos,y
        and #$0F
        jsr @dig
        dey
        bpl @l
        rts
@dig:   ora #$B0
        cmp #$BA
        bcc :+
        adc #6
:       sta PROGRESS,x
        inx
        rts

; ---------------------------------------------------------------------------
; receive side
; ---------------------------------------------------------------------------
; wait_msg: A = wanted type. C clear: header in rxb, data port at the body,
; frame NOT committed (call rx_commit). C set: timeout.
wait_msg:
        sta want
        lda #<TMO_MSG
        sta tmo
        lda #>TMO_MSG
        sta tmo+1
@l:     jsr rx_poll
        cmp #1
        bne @no
        lda r_type
        cmp want
        beq @got
        jsr rx_commit
        jmp @next
@no:    cmp #2
        bne @next
        jsr rx_commit
@next:  lda tmo
        bne :+
        dec tmo+1
:       dec tmo
        lda tmo
        ora tmo+1
        bne @l
        sec
        rts
@got:   clc
        rts

; one poll with every frame consumed (menu idle, ARP wait)
rx_idle:
        jsr rx_poll
        cmp #0
        beq @r
        jsr rx_commit
@r:     rts

; rx_poll: look at the next received frame, if any.
;   A = 0  nothing for the caller (ARP and foreign frames handled/dropped)
;   A = 1  test protocol message: 54 header bytes in rxb, port at the body
;   A = 2  DHCP reply in rxb (only while dhcp_on)
; For 1 and 2 the caller commits with rx_commit.
rx_poll:
        lda #>S0_RX_RSR
        ldx #<S0_RX_RSR
        jsr w_addr
        W_LDA R_DR
        sta rsr+1
        W_LDA R_DR
        sta rsr
        ora rsr+1
        bne @some
        rts                     ; A = 0
@some:  ; the coprocessor writes RSR a byte at a time: read until stable
        lda #>S0_RX_RSR
        ldx #<S0_RX_RSR
        jsr w_addr
        W_LDA R_DR
        tay
        W_LDA R_DR
        cmp rsr
        bne @chg
        cpy rsr+1
        beq @stable
@chg:   sta rsr
        sty rsr+1
        jmp @some
@stable:
        lda rx_rd+1
        and #$1F
        ora #$60
        ldx rx_rd
        jsr w_addr
        W_LDA R_DR              ; MACRAW record length, big-endian,
        sta reclen+1            ; counts its own two bytes
        W_LDA R_DR
        sta reclen
        ; 16 <= reclen <= 1516, reclen <= rsr
        lda reclen+1
        bne :+
        lda reclen
        cmp #16
        bcc @desync
:       lda reclen
        cmp #<1517
        lda reclen+1
        sbc #>1517
        bcs @desync
        lda rsr
        cmp reclen
        lda rsr+1
        sbc reclen+1
        bcs @lenok
@desync:
        INC16 c_desync
        jsr sock_open           ; resets both rings
        lda #0
        rts
@lenok: sec
        lda reclen
        sbc #2
        sta framelen
        lda reclen+1
        sbc #0
        sta framelen+1
        ldx #0
        lda #14
        jsr rx_read_to
        lda rxb+12
        cmp #$08
        bne @drop
        lda rxb+13
        beq @ip
        cmp #$06
        bne @drop
        jmp rx_arp
@drop:  jsr rx_commit
        lda #0
        rts

@ip:    lda #34
        jsr rx_need
        bcc @drop
        lda #34
        jsr rx_read_to
        lda rxb+14
        cmp #$45
        bne @drop
        lda #<(rxb+14)
        sta ptr
        lda #>(rxb+14)
        sta ptr+1
        jsr cksum20
        lda csum
        and csum+1
        cmp #$FF
        beq :+
        INC16 c_badip
        jmp @drop
:       lda rxb+23
        cmp #17                 ; UDP
        bne @drop
        lda #42
        jsr rx_need
        bcc @drop
        ldx #34
        lda #42
        jsr rx_read_to
        lda dhcp_on
        beq @test
        lda rxb+36
        bne @drop
        lda rxb+37
        cmp #68
        bne @drop
        jmp rx_dhcp
@test:  lda rxb+36
        cmp #>MY_PORT
        bne @drop
        lda rxb+37
        cmp #<MY_PORT
        bne @drop
        ldx #3
@a:     lda rxb+30,x
        cmp myip,x
        bne @drop2
        lda rxb+26,x
        cmp srvip,x
        bne @drop2
        dex
        bpl @a
        lda #54
        jsr rx_need
        bcc @drop2
        ldx #42
        lda #54
        jsr rx_read_to
        lda r_magic
        cmp #'U'
        bne @drop2
        lda r_magic+1
        cmp #'2'
        bne @drop2
        lda #1
        rts
@drop2: jmp @drop

; C set when the frame holds at least A bytes
rx_need:
        ldy framelen+1
        bne @y
        cmp framelen
        beq @y
        bcs @n
@y:     sec
        rts
@n:     clc
        rts

; read frame bytes into rxb from index X up to (not including) index A
rx_read_to:
        sta lim
@l:     W_LDA R_DR
        sta rxb,x
        inx
        cpx lim
        bne @l
        rts

; commit the current frame: RX_RD += reclen, RECV, wait for the coprocessor
rx_commit:
        clc
        lda rx_rd
        adc reclen
        sta rx_rd
        lda rx_rd+1
        adc reclen+1
        sta rx_rd+1
        lda #>S0_RX_RD
        ldx #<S0_RX_RD
        jsr w_addr
        lda rx_rd+1
        W_STA R_DR
        lda rx_rd
        W_STA R_DR
        lda #$40                ; RECV
        jmp w_cmd

; ---- ARP ------------------------------------------------------------------
rx_arp: lda #42
        jsr rx_need
        bcs :+
        jmp @drop
:       ldx #14
        lda #42
        jsr rx_read_to
        jsr rx_commit
        lda rxb+21
        cmp #1
        beq @req
        cmp #2
        bne @r
        ldx #3                  ; reply: from the address being resolved?
@c:     lda rxb+28,x
        cmp arpip,x
        bne @r
        dex
        bpl @c
        ldx #5
@m:     lda rxb+22,x
        sta dstmac,x
        dex
        bpl @m
        lda #1
        sta arp_ok
@r:     lda #0
        rts
@drop:  jsr rx_commit
        lda #0
        rts
@req:   lda myip
        ora myip+1
        ora myip+2
        ora myip+3
        beq @r
        ldx #3
@t:     lda rxb+38,x
        cmp myip,x
        bne @r
        dex
        bpl @t
        ldx #5
@f:     lda rxb+6,x             ; back to the asker
        sta arpb,x
        lda rxb+22,x
        sta arpb+32,x
        dex
        bpl @f
        ldx #3
@g:     lda rxb+28,x
        sta arpb+38,x
        dex
        bpl @g
        lda #2
        jsr arp_send
        lda #0
        rts

; A = operation (1 request, 2 reply); addresses other than ours preset
arp_send:
        sta arpb+21
        ldx #5
@m:     lda mymac,x
        sta arpb+6,x
        sta arpb+22,x
        dex
        bpl @m
        ldx #3
@i:     lda myip,x
        sta arpb+28,x
        dex
        bpl @i
        ldx #7
@h:     lda arphdr,x
        sta arpb+12,x
        dex
        bpl @h
        lda #<arpb
        sta txsrc
        lda #>arpb
        sta txsrc+1
        lda #42
        sta pktlen
        lda #0
        sta pktlen+1
        sta patlen
        sta patlen+1
        jmp tx_frame

; resolve the next hop for srvip into dstmac. C set on failure.
resolve:
        ldx #3
@n:     lda srvip,x
        eor myip,x
        and mask,x
        bne @viagw
        dex
        bpl @n
@direct:
        ldx #3
@d:     lda srvip,x
        sta arpip,x
        dex
        bpl @d
        bmi @go
@viagw: lda gw
        ora gw+1
        ora gw+2
        ora gw+3
        beq @direct
        ldx #3
@g:     lda gw,x
        sta arpip,x
        dex
        bpl @g
@go:    lda #0
        sta arp_ok
        sta retry
@try:   ldx #5
@b:     lda #$FF
        sta arpb,x
        lda #0
        sta arpb+32,x
        dex
        bpl @b
        ldx #3
@t:     lda arpip,x
        sta arpb+38,x
        dex
        bpl @t
        lda #1
        jsr arp_send
        lda #<TMO_ARP
        sta tmo
        lda #>TMO_ARP
        sta tmo+1
@w:     jsr rx_idle
        lda arp_ok
        bne @ok
        lda tmo
        bne :+
        dec tmo+1
:       dec tmo
        lda tmo
        ora tmo+1
        bne @w
        inc retry
        lda retry
        cmp #MAXRETRY
        bcc @try
        rts                     ; C set
@ok:    lda #0
        sta retry
        clc
        rts

; ---- DHCP -----------------------------------------------------------------
; rx_poll tail: read the BOOTP message (up to 548 bytes) into rxb+42
rx_dhcp:
        sec
        lda framelen
        sbc #42
        sta dhlen
        lda framelen+1
        sbc #0
        sta dhlen+1
        lda dhlen
        cmp #<549
        lda dhlen+1
        sbc #>549
        bcc :+
        lda #<548
        sta dhlen
        lda #>548
        sta dhlen+1
:       lda #<(rxb+42)
        sta ptr
        lda #>(rxb+42)
        sta ptr+1
        ldx dhlen+1
        ldy #0
        txa
        beq @part
@full:  W_LDA R_DR
        sta (ptr),y
        iny
        bne @full
        inc ptr+1
        dex
        bne @full
@part:  cpy dhlen
        beq @done
        W_LDA R_DR
        sta (ptr),y
        iny
        bne @part
@done:  lda #2
        rts

; DHCP client: DISCOVER/OFFER/REQUEST/ACK. C set on failure.
dhcp:   lda #1
        sta dhcp_on
        lda #0
        sta myip
        sta myip+1
        sta myip+2
        sta myip+3
        sta retry
        inc xid+3               ; one id for the whole exchange: an OFFER
@disc:  lda #1                  ; that answers an earlier DISCOVER counts
        jsr dhcp_send
        lda #2                  ; OFFER
        jsr dhcp_wait
        bcs @again
        ldx #3
@o:     lda rxb+42+16,x         ; yiaddr
        sta dh_ip,x
        lda dh_srv,x
        sta dh_sid,x
        dex
        bpl @o
        lda #3                  ; REQUEST
        jsr dhcp_send
        lda #5                  ; ACK
        jsr dhcp_wait
        bcs @again
        ldx #3
@a:     lda rxb+42+16,x
        sta myip,x
        lda dh_mask,x
        sta mask,x
        lda dh_gw,x
        sta gw,x
        dex
        bpl @a
        lda #0
        sta dhcp_on
        clc
        rts
@again: inc retry
        lda retry
        cmp #MAXRETRY
        bcc @disc
        lda #0
        sta dhcp_on
        sec
        rts

; wait for a DHCP message of type A for our xid; options parsed. C set: none
dhcp_wait:
        sta want
        lda #<TMO_DHCP
        sta tmo
        lda #>TMO_DHCP
        sta tmo+1
@l:     jsr rx_poll
        cmp #2
        beq @msg
        cmp #1
        bne @next
        jsr rx_commit
@next:  lda tmo
        bne :+
        dec tmo+1
:       dec tmo
        lda tmo
        ora tmo+1
        bne @l
        sec
        rts
@msg:   jsr rx_commit
        lda rxb+42
        cmp #2                  ; BOOTREPLY
        bne @next
        ldx #3
@x:     lda rxb+42+4,x
        cmp xid,x
        bne @next
        dex
        bpl @x
        jsr dhcp_opts
        lda dh_type
        cmp want
        bne @next
        clc
        rts

; walk the options of the reply in rxb: type, mask, router, server id
dhcp_opts:
        lda #0
        sta dh_type
        sta dh_gw
        sta dh_gw+1
        sta dh_gw+2
        sta dh_gw+3
        sta dh_mask+3
        lda #255
        sta dh_mask
        sta dh_mask+1
        sta dh_mask+2
        clc
        lda #<(rxb+42)
        adc dhlen
        sta endp
        lda #>(rxb+42)
        adc dhlen+1
        sta endp+1
        lda #<(rxb+42+240)
        sta ptr
        lda #>(rxb+42+240)
        sta ptr+1
@o:     lda ptr                 ; room for code + length?
        clc
        adc #2
        tax
        lda ptr+1
        adc #0
        cmp endp+1
        bcc @in
        bne @r
        cpx endp
        bcc @in
        beq @in
@r:     rts
@in:    ldy #0
        lda (ptr),y
        bne :+
        lda #1                  ; pad
        bne @adv
:       cmp #255
        beq @r
        ldx #dh_mask-dh_vals
        cmp #1
        beq @four
        ldx #dh_gw-dh_vals
        cmp #3
        beq @four
        ldx #dh_srv-dh_vals
        cmp #54
        beq @four
        cmp #53
        bne @skip
        ldy #2
        lda (ptr),y
        sta dh_type
        jmp @skip
@four:  ldy #1
        lda (ptr),y
        cmp #4
        bcc @skip
        ldy #2
@f:     lda (ptr),y
        sta dh_vals,x
        inx
        iny
        cpy #6
        bne @f
@skip:  ldy #1
        lda (ptr),y
        clc
        adc #2
@adv:   clc
        adc ptr
        sta ptr
        bcc @o
        inc ptr+1
        bne @o

; build and send a DHCP message of type A (1 DISCOVER, 3 REQUEST)
dhcp_send:
        pha
        lda #<pkt
        sta ptr
        lda #>pkt
        sta ptr+1
        ldy #0
        tya
@z:     sta (ptr),y
        iny
        bne @z
        inc ptr+1
@z2:    sta (ptr),y             ; 256..341
        iny
        cpy #342-256
        bne @z2
        ldx #5
@m:     lda #$FF
        sta pkt,x
        lda mymac,x
        sta pkt+6,x
        sta pkt+42+28,x         ; chaddr
        dex
        bpl @m
        lda #$08
        sta pkt+12
        lda #$45
        sta pkt+14
        lda #>328
        sta pkt+16
        lda #<328
        sta pkt+17
        lda #64
        sta pkt+22
        lda #17
        sta pkt+23
        lda #$FF
        sta pkt+30
        sta pkt+31
        sta pkt+32
        sta pkt+33
        lda #68
        sta pkt+35
        lda #67
        sta pkt+37
        lda #>308
        sta pkt+38
        lda #<308
        sta pkt+39
        lda #1
        sta pkt+42              ; BOOTREQUEST
        sta pkt+43              ; Ethernet
        lda #6
        sta pkt+44
        ldx #3
@x:     lda xid,x
        sta pkt+42+4,x
        lda cookie,x
        sta pkt+42+236,x
        dex
        bpl @x
        lda #$80
        sta pkt+42+10           ; broadcast flag
        lda #53
        sta pkt+282
        lda #1
        sta pkt+283
        pla
        sta pkt+284
        ldy #3                  ; next option index after 282
        cmp #3
        bne @plist
        lda #50                 ; requested address
        sta pkt+285
        lda #4
        sta pkt+286
        lda #54                 ; server identifier
        sta pkt+291
        lda #4
        sta pkt+292
        ldx #3
@r:     lda dh_ip,x
        sta pkt+287,x
        lda dh_sid,x
        sta pkt+293,x
        dex
        bpl @r
        ldy #15
@plist: ldx #0
@p:     lda paramreq,x
        sta pkt+282,y
        iny
        inx
        cpx #paramreq_end-paramreq
        bne @p
        jsr ip_finish
        lda #<342
        sta pktlen
        lda #>342
        sta pktlen+1
        lda #0
        sta patlen
        sta patlen+1
        lda #<pkt
        sta txsrc
        lda #>pkt
        sta txsrc+1
        jmp tx_frame

; ---------------------------------------------------------------------------
; transmit side
; ---------------------------------------------------------------------------
; static part of the test datagram header
build_hdr:
        ldx #5
@m:     lda dstmac,x
        sta pkt,x
        lda mymac,x
        sta pkt+6,x
        dex
        bpl @m
        ldx #3
@i:     lda myip,x
        sta pkt+26,x
        lda srvip,x
        sta pkt+30,x
        dex
        bpl @i
        lda #$08
        sta pkt+12
        lda #$45
        sta pkt+14
        lda #0
        sta pkt+13
        sta pkt+15
        sta pkt+20
        sta pkt+21
        sta pkt+40              ; UDP checksum 0: the pattern check must see
        sta pkt+41              ; damaged data, not have the stack drop it
        lda #64
        sta pkt+22
        lda #17
        sta pkt+23
        lda #>MY_PORT
        sta pkt+34
        lda #<MY_PORT
        sta pkt+35
        MOV16 pkt+36, srvport
        lda #'U'
        sta h_magic
        lda #'2'
        sta h_magic+1
        rts

; send the test datagram in pkt: 12-byte message header plus patlen pattern
udp_send:
        clc
        lda patlen
        adc #40                 ; IP total = 20 + 8 + 12 + pattern
        sta pkt+17
        lda patlen+1
        adc #0
        sta pkt+16
        clc
        lda patlen
        adc #20                 ; UDP length
        sta pkt+39
        lda patlen+1
        adc #0
        sta pkt+38
        jsr ip_finish
        lda #54
        sta pktlen
        lda #0
        sta pktlen+1
        lda #<pkt
        sta txsrc
        lda #>pkt
        sta txsrc+1
        ; fall through

; tx_frame: pktlen bytes from (txsrc), then patlen pattern bytes for poff,
; zero-padded to 60, queued and sent
tx_frame:
        lda tx_wr+1
        and #$1F
        ora #$40
        ldx tx_wr
        jsr w_addr
        MOV16 ptr, txsrc
        ldy #0
        ldx pktlen+1
        beq @part
@full:  lda (ptr),y
        W_STA R_DR
        iny
        bne @full
        inc ptr+1
        dex
        bne @full
@part:  cpy pktlen
        beq @pat
        lda (ptr),y
        W_STA R_DR
        iny
        bne @part
@pat:   lda patlen
        ora patlen+1
        beq :+
        jsr tx_pattern
:       clc
        lda pktlen
        adc patlen
        sta framelen
        lda pktlen+1
        adc patlen+1
        sta framelen+1
        bne @send
        lda #60
        sec
        sbc framelen
        bcc @send
        beq @send
        tax
        lda #0
@padl:  W_STA R_DR
        dex
        bne @padl
        lda #60
        sta framelen
@send:  clc
        lda tx_wr
        adc framelen
        sta tx_wr
        lda tx_wr+1
        adc framelen+1
        sta tx_wr+1
        lda #>S0_TX_WR
        ldx #<S0_TX_WR
        jsr w_addr
        lda tx_wr+1
        W_STA R_DR
        lda tx_wr
        W_STA R_DR
        lda #$20                ; SEND
        jmp w_cmd

; IP identification and header checksum for the header in pkt
ip_finish:
        inc ipid+1
        bne :+
        inc ipid
:       lda ipid
        sta pkt+18
        lda ipid+1
        sta pkt+19
        lda #0
        sta pkt+24
        sta pkt+25
        lda #<(pkt+14)
        sta ptr
        lda #>(pkt+14)
        sta ptr+1
        jsr cksum20
        lda csum
        eor #$FF
        sta pkt+24
        lda csum+1
        eor #$FF
        sta pkt+25
        rts

; ones-complement sum of the 20 bytes at (ptr): csum = high, csum+1 = low
cksum20:
        lda #0
        sta csum
        sta csum+1
        tay
        ldx #10
        clc
@l:     lda (ptr),y
        adc csum
        sta csum
        iny
        lda (ptr),y
        adc csum+1
        sta csum+1
        iny
        dex
        bne @l
        ldx #2                  ; fold the carries back in
@c:     lda csum
        adc #0
        sta csum
        lda csum+1
        adc #0
        sta csum+1
        dex
        bne @c
        rts

; ---------------------------------------------------------------------------
; the test pattern: byte i of the datagram at stream offset poff is
;   (i & $FF) ^ key(i >> 8),
;   key(p) = T[T[T[(poff0 + p) & $FF] ^ poff1] ^ poff2] ^ poff3,
;   T[x] = (x * 181 + 67) & $FF
; ---------------------------------------------------------------------------
calc_key:
        lda poff
        clc
        adc page
        tax
        lda ttab,x
        eor poff+1
        tax
        lda ttab,x
        eor poff+2
        tax
        lda ttab,x
        eor poff+3
        sta key
        rts

; write patlen pattern bytes to the data port
tx_pattern:
        lda #0
        sta page
        lda patlen+1
        sta cnt
        beq @last
@pg:    jsr calc_key
        ldy #0
@l:     tya
        eor key
        W_STA R_DR
        iny
        bne @l
        inc page
        dec cnt
        bne @pg
@last:  lda patlen
        beq @done
        sta lim
        jsr calc_key
        ldy #0
@l2:    tya
        eor key
        W_STA R_DR
        iny
        cpy lim
        bne @l2
@done:  rts

; read patlen bytes from the data port and compare with the pattern
rx_verify:
        lda #0
        sta page
        lda patlen+1
        sta cnt
        beq @last
@pg:    jsr calc_key
        ldy #0
@l:     tya
        eor key
        W_EOR R_DR
        beq @ok
        jsr mismatch
@ok:    iny
        bne @l
        inc page
        dec cnt
        bne @pg
@last:  lda patlen
        beq @done
        sta lim
        jsr calc_key
        ldy #0
@l2:    tya
        eor key
        W_EOR R_DR
        beq @ok2
        jsr mismatch
@ok2:   iny
        cpy lim
        bne @l2
@done:  rts

; A = expected ^ got, Y = index in page. Keeps Y.
mismatch:
        sta diff
        lda errcnt
        ora errcnt+1
        ora errcnt+2
        ora errcnt+3
        bne @count
        tya
        clc
        adc poff
        sta errofs
        lda page
        adc poff+1
        sta errofs+1
        lda #0
        adc poff+2
        sta errofs+2
        lda #0
        adc poff+3
        sta errofs+3
        tya
        eor key
        sta errexp
        eor diff
        sta errgot
@count: inc errcnt
        bne @r
        inc errcnt+1
        bne @r
        inc errcnt+2
        bne @r
        inc errcnt+3
@r:     rts

; ---------------------------------------------------------------------------
; card
; ---------------------------------------------------------------------------
; point every card access at the chosen slot
patch_slot:
        lda slot
        asl
        asl
        asl
        asl
        ora #$80
        sta lim
        lda #<__FIXUPS_LOAD__
        sta ptr2
        lda #>__FIXUPS_LOAD__
        sta ptr2+1
        lda #<(__FIXUPS_SIZE__/2)
        sta cnt
@l:     ldy #0
        lda (ptr2),y
        sta ptr
        iny
        lda (ptr2),y
        sta ptr+1
        dey
        lda (ptr),y
        and #$0F
        ora lim
        sta (ptr),y
        clc
        lda ptr2
        adc #2
        sta ptr2
        bcc :+
        inc ptr2+1
:       dec cnt
        bne @l
        rts

; A = address high, X = address low
w_addr: W_STA R_AH
        W_STX R_AL
        rts

; w_cmd: write command A to S0_CR and wait for the coprocessor to accept it
; (it zeroes Sn_CR). A command still there after CR_T1 is a CARD event. It is
; then sorted by what can be seen of it, and issued again, which is harmless
; for SEND and RECV whether or not the first one was executed:
;   LATE   (stall watch on) Sn_CR cleared by itself within about 5 s more
;   SEND DONE / LOST   S0_TX_RD had / had not caught up with S0_TX_WR
;   RECV STALE / OTHER S0_RX_RSR still as read before the frame was
;          consumed (not executed) / changed (executed, or a frame came in)
;   REISSUED OK  the second or a later issue was accepted
; C set when it is still not accepted after CR_TRIES.
w_cmd:  sta lastcmd
        lda #CR_TRIES
        sta cmdtries
        lda #0
        sta cmdseen
@issue: lda #>S0_CR
        ldx #<S0_CR
        jsr w_addr
        lda lastcmd
        W_STA R_DR
        ldx #CR_T1
        jsr cr_poll
        bcc @ok
        lda cmdseen
        bne @again
        inc cmdseen
        INC16 c_card
        lda diag
        beq @sort
        ldx #CR_T2
        jsr cr_poll
        bcc @late
        ldx #CR_T2
        jsr cr_poll
        bcs @sort
@late:  INC16 d_late
        clc
        rts
@sort:  jsr cmd_sort
@again: dec cmdtries
        bne @issue
        sec
        rts
@ok:    lda cmdseen
        beq @r
        INC16 d_rok
@r:     clc
        rts

; poll S0_CR up to X * 256 times; C clear as soon as it reads zero
cr_poll:
        stx crt+1
        lda #0
        sta crt
@l:     lda #>S0_CR
        ldx #<S0_CR
        jsr w_addr
        W_LDA R_DR
        beq @ok
        dec crt
        bne @l
        dec crt+1
        bne @l
        sec
        rts
@ok:    clc
        rts

cmd_sort:
        lda lastcmd
        cmp #$20
        bne @rx
        lda #$04                ; S0_TX_RD
        ldx #$22
        jsr w_addr
        W_LDA R_DR
        cmp tx_wr+1
        bne @slost
        W_LDA R_DR
        cmp tx_wr
        bne @slost
        INC16 d_sdone
        rts
@slost: INC16 d_slost
        rts
@rx:    cmp #$40
        bne @r
        lda #>S0_RX_RSR
        ldx #<S0_RX_RSR
        jsr w_addr
        W_LDA R_DR
        cmp rsr+1
        bne @rother
        W_LDA R_DR
        cmp rsr
        bne @rother
        INC16 d_rstale
        rts
@rother:
        INC16 d_rother
@r:     rts

; detect the W5100, choose the MAC, open socket 0 in MACRAW. C set: no card
card_init:
        lda #$80                ; software reset
        W_STA R_MR
        lda #$03                ; indirect bus, address auto-increment
        W_STA R_MR
        W_LDA R_MR
        cmp #$03
        bne @no
        lda #$00                ; RTR reset default $07D0
        ldx #$17
        jsr w_addr
        W_LDA R_DR
        cmp #$07
        bne @no
        W_LDA R_DR
        cmp #$D0
        beq @yes
@no:    sec
        rts
@yes:   lda #$00                ; SHAR: the card preloads its uplink MAC
        ldx #$09
        jsr w_addr
        ldx #0
@rm:    W_LDA R_DR
        sta mymac,x
        inx
        cpx #6
        bne @rm
        ; our own locally administered MAC 02:A2:xx:xx:xx:xx keeps the last
        ; four bytes, so two cards differ and DHCP gives each its own lease
        lda #$02
        sta mymac
        lda #$A2
        sta mymac+1
        lda mymac+2
        ora mymac+3
        ora mymac+4
        ora mymac+5
        bne :+
        lda #$F5
        sta mymac+2
        lda slot
        sta mymac+5
:       ldx #3
@xi:    lda mymac+2,x
        sta xid,x
        dex
        bpl @xi
        ; fall through

; (re)open socket 0: MAC, 8 KB rings, MACRAW with MAC filter. C set: failed
sock_open:
        lda #$00
        ldx #$09
        jsr w_addr
        ldx #0
@wm:    lda mymac,x
        W_STA R_DR
        inx
        cpx #6
        bne @wm
        lda #$00                ; RMSR, TMSR: all 8 KB to socket 0
        ldx #$1A
        jsr w_addr
        lda #$03
        W_STA R_DR
        W_STA R_DR
        lda #$04                ; S0_MR
        ldx #$00
        jsr w_addr
        lda #$44                ; MACRAW + MAC filter
        W_STA R_DR
        lda #$01                ; OPEN
        jsr w_cmd
        lda #0
        sta rx_rd
        sta rx_rd+1
        sta tx_wr
        sta tx_wr+1
        sta crt
        sta crt+1
@l:     lda #>S0_SR
        ldx #<S0_SR
        jsr w_addr
        W_LDA R_DR
        cmp #$42                ; SOCK_MACRAW
        beq @ok
        inc crt
        bne @l
        inc crt+1
        bne @l
        sec
        rts
@ok:    clc
        rts

; ---------------------------------------------------------------------------
; console
; ---------------------------------------------------------------------------
; print the zero-terminated string that follows the JSR
prinl:  pla
        sta ptr2
        pla
        sta ptr2+1
@l:     inc ptr2
        bne :+
        inc ptr2+1
:       ldy #0
        lda (ptr2),y
        beq @done
        ora #$80
        jsr COUT
        jmp @l
@done:  lda ptr2+1
        pha
        lda ptr2
        pha
        rts

; read a line into INBUF; returns length in X and A (Z set when empty)
getline:
        jsr GETLN1
        txa
        rts

; parse an unsigned decimal at INBUF,Y into num (16 bit); Y left at the
; first non-digit. C set when there is no digit or the value overflows.
parse_dec:
        lda #0
        sta num
        sta num+1
        sta cnt
@l:     lda INBUF,y
        and #$7F
        sec
        sbc #'0'
        bcc @end
        cmp #10
        bcs @end
        pha
        lda num+1               ; num * 10 + digit
        sta num+3
        lda num
        asl
        rol num+3
        bcs @ovf
        asl
        rol num+3
        bcs @ovf
        clc
        adc num
        sta num
        lda num+3
        adc num+1
        bcs @ovf
        sta num+1
        asl num
        rol num+1
        bcs @ovf
        pla
        clc
        adc num
        sta num
        bcc :+
        inc num+1
        beq @ovf2
:       inc cnt
        iny
        bne @l
@end:   lda cnt
        beq @bad
        clc
        rts
@ovf:   pla
@ovf2:
@bad:   sec
        rts

; parse a.b.c.d at INBUF,Y into ipvars,X. C set on error.
parse_ip:
        stx page
        lda #4
        sta lim
@l:     jsr parse_dec
        bcs @bad
        lda num+1
        bne @bad
        ldx page
        lda num
        sta ipvars,x
        inc page
        dec lim
        beq @ok
        lda INBUF,y
        and #$7F
        cmp #'.'
        bne @bad
        iny
        bne @l
@ok:    clc
        rts
@bad:   sec
        rts

; print the address at ipvars,X
print_ip:
        stx page
        lda #4
        sta lim
@l:     ldx page
        lda ipvars,x
        ldx #0
        jsr print_dec16
        inc page
        dec lim
        beq @r
        lda #'.'|$80
        jsr COUT
        jmp @l
@r:     rts

; print A (low) / X (high) in decimal
print_dec16:
        sta num
        stx num+1
        lda #0
        sta num+2
        sta num+3
        ; fall through with A = 0

; print num (32 bit) in decimal with A digits after the point. Uses num.
print_dec32:
        sta diff                ; digits after the point
        ldx #0                  ; power index (0 = 10^9)
        stx key                 ; set once a digit has been printed
@p:     ldy #0                  ; digit
@s:     lda num                 ; num >= pow ?
        cmp pow10_0,x
        lda num+1
        sbc pow10_1,x
        lda num+2
        sbc pow10_2,x
        lda num+3
        sbc pow10_3,x
        bcc @out
        lda num
        sbc pow10_0,x
        sta num
        lda num+1
        sbc pow10_1,x
        sta num+1
        lda num+2
        sbc pow10_2,x
        sta num+2
        lda num+3
        sbc pow10_3,x
        sta num+3
        iny
        bne @s
@out:   tya
        bne @show
        lda key
        bne @show0
        ; a leading zero: print it only from the units place of the integer
        ; part onwards
        txa
        clc
        adc diff
        cmp #9
        bcc @nxt
@show0: tya
@show:  ora #$B0
        jsr COUT
        inc key
@nxt:   ; point after the units digit of the integer part
        lda diff
        beq @np
        txa
        clc
        adc diff
        cmp #9
        bne @np
        lda #'.'|$80
        jsr COUT
@np:    inx
        cpx #10
        bne @p
        rts

; ===========================================================================
        .segment "RODATA"
; ===========================================================================
pow10_0: .byte <1000000000, <100000000, <10000000, <1000000, <100000, <10000, <1000, <100, <10, <1
pow10_1: .byte >1000000000, >100000000, >10000000, >1000000, >100000, >10000, >1000, >100, >10, >1
pow10_2: .byte ^1000000000, ^100000000, ^10000000, ^1000000, ^100000, ^10000, ^1000, ^100, ^10, ^1
pow10_3: .byte 1000000000>>24, 100000000>>24, 10000000>>24, 0, 0, 0, 0, 0, 0, 0

arphdr: .byte $08, $06, $00, $01, $08, $00, $06, $04
cookie: .byte $63, $82, $53, $63
paramreq:
        .byte 55, 3, 1, 3, 6, 255
paramreq_end:
quitparm:
        .byte 4, 0, 0, 0, 0, 0, 0

ttab:
        .repeat 256, I
        .byte <(I*181+67)
        .endrepeat

; ===========================================================================
        .segment "DATA"
; ===========================================================================
slot:   .byte 3
kb:     .word 256
psize:  .word 1024
burst:  .byte 4
diag:   .byte 0                 ; stall watch (menu D)
ipvars:
myip:   .byte 0, 0, 0, 0
mask:   .byte 255, 255, 255, 0
gw:     .byte 0, 0, 0, 0
srvip:  .byte 0, 0, 0, 0
srvport: .byte >6502, <6502     ; network order

; ===========================================================================
        .segment "BSS"
; ===========================================================================
mymac:  .res 6
dstmac: .res 6
arpip:  .res 4
arp_ok: .res 1
dhcp_on: .res 1
xid:    .res 4
dh_ip:  .res 4
dh_sid: .res 4
dh_type: .res 1
dh_vals:
dh_mask: .res 4
dh_gw:  .res 4
dh_srv: .res 4
dhlen:  .res 2
ipid:   .res 2
csum:   .res 2
rx_rd:  .res 2
tx_wr:  .res 2
rsr:    .res 2
reclen: .res 2
framelen: .res 2
pktlen: .res 2
patlen: .res 2
txsrc:  .res 2
poff:   .res 4
total:  .res 4
bstart: .res 4
dlen:   .res 2
num:    .res 4
want:   .res 1
mode:   .res 1
status: .res 1
bid:    .res 1
bleft:  .res 1
session: .res 2
lastcmd: .res 1
cmdtries: .res 1
cmdseen: .res 1

test_begin:                     ; cleared at the start of each test
pos:    .res 4
retry:  .res 1
errcnt: .res 4
errofs: .res 4
errexp: .res 1
errgot: .res 1
counters:
c_tmo:  .res 2
c_resent: .res 2
c_oos:  .res 2
c_badip: .res 2
c_badfrm: .res 2
c_desync: .res 2
c_card: .res 2
counters_end:
d_late: .res 2                  ; what became of the c_card commands
d_rok:  .res 2
d_sdone: .res 2
d_slost: .res 2
d_rstale: .res 2
d_rother: .res 2
test_end:

lt_begin:
lt_pass: .res 2
lt_err: .res 4
lt_other: .res 2
lt_fail: .res 2
lt_end:

resb:                           ; RESULT body
res_ms: .res 4
res_rate: .res 4
res_bytes: .res 4
res_mism: .res 4
res_first: .res 4
res_exp: .res 1
res_got: .res 1
res_oos: .res 2

arpb:   .res 42
pkt:    .res 342
rxb:    .res 600
