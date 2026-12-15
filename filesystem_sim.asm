; ============================================================
;   FILE SYSTEM SIMULATOR - x86 MASM Assembly
;   Virtual Disk | FAT Table | Menu-Driven Interface
;   Features: Create, Write, Read, Delete, Search, Dir, Status
; ============================================================

.386
.model flat, stdcall
option casemap:none

; ─────────────────────────────────────────────────────────────
;  INCLUDES & LIBRARIES
; ─────────────────────────────────────────────────────────────
include windows.inc
include kernel32.inc
include masm32.inc
includelib kernel32.lib
includelib masm32.lib

; ─────────────────────────────────────────────────────────────
;  CONSTANTS
; ─────────────────────────────────────────────────────────────
DISK_SIZE       EQU 4096        ; Total virtual disk size (bytes)
BLOCK_SIZE      EQU 128         ; Each block = 128 bytes
NUM_BLOCKS      EQU 32          ; 4096 / 128 = 32 blocks
MAX_FILES       EQU 16          ; Max files in directory
FILENAME_LEN    EQU 12          ; 8.3 filename format (max 12 chars)
FAT_FREE        EQU 0000h       ; Block is free
FAT_EOF         EQU 0FFFFh      ; End of file chain
FAT_RESERVED    EQU 0FFFEh      ; Reserved block (boot/FAT region)
DIR_ENTRY_SIZE  EQU 32          ; Each directory entry = 32 bytes
BOOT_BLOCKS     EQU 2           ; Blocks 0-1 reserved for boot + FAT
DIR_BLOCK       EQU 2           ; Directory starts at block 2
DATA_START      EQU 4           ; Data blocks start at block 4

; ─────────────────────────────────────────────────────────────
;  DATA SEGMENT
; ─────────────────────────────────────────────────────────────
.data

; ── Virtual Disk (4 KB in memory) ───────────────────────────
virtualDisk     db DISK_SIZE dup(0)

; ── FAT Table (32 entries × 2 bytes = 64 bytes) ─────────────
; Stored inside virtualDisk at offset 0 (block 0)
; We mirror it here for fast access
fatTable        dw NUM_BLOCKS dup(FAT_FREE)

; ── Directory Table (16 entries × 32 bytes = 512 bytes) ─────
; Stored in virtualDisk at block 2
; Entry layout (32 bytes):
;   [0..11]  filename (ASCIIZ, padded with 0)
;   [12]     attributes (0=free, 1=file, 2=deleted)
;   [13]     reserved
;   [14..15] startBlock (WORD)
;   [16..19] fileSize   (DWORD)
;   [20..31] reserved
dirTable        db (MAX_FILES * DIR_ENTRY_SIZE) dup(0)

; ── I/O Buffers ─────────────────────────────────────────────
inputBuf        db 256 dup(0)
writeBuf        db BLOCK_SIZE * 8 dup(0)   ; up to 8 blocks of write data
readBuf         db BLOCK_SIZE * 8 dup(0)

; ── String Constants ────────────────────────────────────────
banner          db "============================================", 13, 10
                db "   FAT FILE SYSTEM SIMULATOR  (x86 MASM)   ", 13, 10
                db "   Virtual Disk: 4KB | Block: 128B | FAT16  ", 13, 10
                db "============================================", 13, 10, 0

menuStr         db 13, 10
                db "  [1] Create File       [5] Search File", 13, 10
                db "  [2] Write to File     [6] Directory List", 13, 10
                db "  [3] Read File         [7] Disk Status", 13, 10
                db "  [4] Delete File       [8] Format Disk", 13, 10
                db "  [0] Exit", 13, 10
                db 13, 10
                db "  Choice: ", 0

promptFile      db "  Filename (max 12 chars): ", 0
promptData      db "  Enter data to write: ", 0
msgCreated      db "  [OK] File created.", 13, 10, 0
msgDeleted      db "  [OK] File deleted.", 13, 10, 0
msgFormatted    db "  [OK] Disk formatted.", 13, 10, 0
msgNotFound     db "  [ERR] File not found.", 13, 10, 0
msgDiskFull     db "  [ERR] Disk full - no free blocks.", 13, 10, 0
msgDirFull      db "  [ERR] Directory full.", 13, 10, 0
msgExists       db "  [ERR] File already exists.", 13, 10, 0
msgNoData       db "  [ERR] File is empty.", 13, 10, 0
msgReadHdr      db 13, 10, "  --- File Contents ---", 13, 10, 0
msgReadEnd      db "  -----------------------", 13, 10, 0
msgDirHdr       db 13, 10, "  NAME         SIZE   START", 13, 10
                db "  ------------ ------ -----", 13, 10, 0
msgDirEmpty     db "  (no files)", 13, 10, 0
msgStatusHdr    db 13, 10, "  BLOCK MAP (F=Free, U=Used, R=Reserved)", 13, 10
                db "  ", 0
msgBlockF       db "F ", 0
msgBlockU       db "U ", 0
msgBlockR       db "R ", 0
msgNewline      db 13, 10, 0
msgFound        db "  [FOUND] File exists - Start Block: ", 0
msgSizeLabel    db "   Bytes: ", 0
msgSearchNo     db "  [NOT FOUND]", 13, 10, 0
msgFreeBlocks   db 13, 10, "  Free Blocks: ", 0
msgUsedBlocks   db "  Used Blocks: ", 0
msgTotalKB      db "  Total Disk  : 4 KB  |  Block Size: 128 B", 13, 10, 0
msgGoodbye      db 13, 10, "  Goodbye!", 13, 10, 0
msgSpace        db " ", 0
msgColon        db ": ", 0
msgTab          db "  ", 0

; scratch number buffer
numBuf          db 16 dup(0)

; ─────────────────────────────────────────────────────────────
;  UNINITIALIZED DATA
; ─────────────────────────────────────────────────────────────
.data?
hStdIn          HANDLE ?
hStdOut         HANDLE ?
bytesRead       DWORD ?
bytesWritten    DWORD ?

; ─────────────────────────────────────────────────────────────
;  CODE SEGMENT
; ─────────────────────────────────────────────────────────────
.code

; ════════════════════════════════════════════════════════════
;  ENTRY POINT
; ════════════════════════════════════════════════════════════
start:
    ; Get console handles
    invoke GetStdHandle, STD_INPUT_HANDLE
    mov hStdIn, eax
    invoke GetStdHandle, STD_OUTPUT_HANDLE
    mov hStdOut, eax

    ; Initialize FAT (mark boot/FAT blocks and dir blocks as reserved)
    call initDisk

    ; Show banner
    lea esi, banner
    call printStr

mainLoop:
    lea esi, menuStr
    call printStr

    ; Read user choice (single char)
    invoke ReadConsole, hStdIn, addr inputBuf, 255, addr bytesRead, 0

    ; Parse first character of input
    movzx eax, byte ptr [inputBuf]

    cmp al, '0'
    je  doExit
    cmp al, '1'
    je  doCreate
    cmp al, '2'
    je  doWrite
    cmp al, '3'
    je  doRead
    cmp al, '4'
    je  doDelete
    cmp al, '5'
    je  doSearch
    cmp al, '6'
    je  doDir
    cmp al, '7'
    je  doStatus
    cmp al, '8'
    je  doFormat

    jmp mainLoop

; ────────────────────────────────────────────────────────────
doExit:
    invoke WriteConsole, hStdOut, addr msgGoodbye, sizeof msgGoodbye - 1, addr bytesWritten, 0
    invoke ExitProcess, 0

doCreate:
    call createFile_proc
    jmp  mainLoop

doWrite:
    call writeFile_proc
    jmp  mainLoop

doRead:
    call readFile_proc
    jmp  mainLoop

doDelete:
    call deleteFile_proc
    jmp  mainLoop

doSearch:
    call searchFile_proc
    jmp  mainLoop

doDir:
    call listDir_proc
    jmp  mainLoop

doStatus:
    call diskStatus_proc
    jmp  mainLoop

doFormat:
    call formatDisk_proc
    jmp  mainLoop


; ════════════════════════════════════════════════════════════
;  PROC: initDisk
;  Initialize FAT and directory area on startup
; ════════════════════════════════════════════════════════════
initDisk proc
    ; Mark blocks 0-3 as FAT_RESERVED (boot + FAT + dir blocks)
    mov ecx, 0
@@markReserved:
    cmp ecx, DATA_START
    jge @@initDone
    mov word ptr [fatTable + ecx * 2], FAT_RESERVED
    inc ecx
    jmp @@markReserved
@@initDone:
    ; Flush FAT into virtual disk block 0
    call flushFAT
    ret
initDisk endp

; ════════════════════════════════════════════════════════════
;  PROC: flushFAT  — copy fatTable[] into virtualDisk block 0
; ════════════════════════════════════════════════════════════
flushFAT proc
    lea esi, fatTable
    lea edi, virtualDisk
    mov ecx, NUM_BLOCKS     ; 32 words = 64 bytes
    rep movsw
    ret
flushFAT endp

; ════════════════════════════════════════════════════════════
;  PROC: flushDir  — copy dirTable[] into virtualDisk block 2-3
; ════════════════════════════════════════════════════════════
flushDir proc
    lea esi, dirTable
    lea edi, virtualDisk
    add edi, DIR_BLOCK * BLOCK_SIZE     ; offset = 2 * 128 = 256
    mov ecx, MAX_FILES * DIR_ENTRY_SIZE ; 16 * 32 = 512 bytes
    rep movsb
    ret
flushDir endp

; ════════════════════════════════════════════════════════════
;  PROC: findFreeBlock
;  Returns: EAX = free block index, or -1 if none
; ════════════════════════════════════════════════════════════
findFreeBlock proc
    mov ecx, DATA_START         ; start from data area
@@loop:
    cmp ecx, NUM_BLOCKS
    jge @@none
    movzx eax, word ptr [fatTable + ecx * 2]
    cmp ax, FAT_FREE
    je  @@found
    inc ecx
    jmp @@loop
@@none:
    mov eax, -1
    ret
@@found:
    mov eax, ecx
    ret
findFreeBlock endp

; ════════════════════════════════════════════════════════════
;  PROC: findFreeDirEntry
;  Returns: EAX = entry index (0-based), or -1 if full
; ════════════════════════════════════════════════════════════
findFreeDirEntry proc
    mov ecx, 0
@@loop:
    cmp ecx, MAX_FILES
    jge @@none
    ; attribute byte is at offset 12 of each entry
    push ecx
    imul ecx, ecx, DIR_ENTRY_SIZE
    movzx eax, byte ptr [dirTable + ecx + 12]
    pop ecx
    cmp al, 0       ; 0 = free
    je  @@found
    cmp al, 2       ; 2 = deleted (reuse)
    je  @@found
    inc ecx
    jmp @@loop
@@none:
    mov eax, -1
    ret
@@found:
    mov eax, ecx
    ret
findFreeDirEntry endp

; ════════════════════════════════════════════════════════════
;  PROC: findFileByName
;  Input:  ESI = pointer to filename string
;  Returns: EAX = dir entry index, or -1 if not found
; ════════════════════════════════════════════════════════════
findFileByName proc
    push esi
    push ebx
    push ecx
    push edx
    push edi

    mov edx, esi            ; preserve search filename pointer
    mov ebx, 0              ; entry index
@@outer:
    cmp ebx, MAX_FILES
    jge @@notFound

    ; Calculate entry offset once
    imul ecx, ebx, DIR_ENTRY_SIZE

    ; Check attribute: must be 1 (active file)
    movzx eax, byte ptr [dirTable + ecx + 12]
    cmp al, 1
    jne @@nextEntry

    ; Compare filename (up to FILENAME_LEN bytes)
    lea edi, [dirTable + ecx]
    mov esi, edx
    mov ecx, FILENAME_LEN
@@cmpLoop:
    mov al, [esi]
    mov ah, [edi]
    cmp al, ah
    jne @@nextEntry
    cmp al, 0
    je  @@matched           ; both ended same char = match
    inc esi
    inc edi
    loop @@cmpLoop
    ; Fell through loop - matched FILENAME_LEN chars

@@matched:
    mov eax, ebx
    pop edi
    pop edx
    pop ecx
    pop ebx
    pop esi
    ret

@@nextEntry:
    inc ebx
    jmp @@outer

@@notFound:
    mov eax, -1
    pop edi
    pop edx
    pop ecx
    pop ebx
    pop esi
    ret
findFileByName endp

; ════════════════════════════════════════════════════════════
;  PROC: copyFilename
;  Input:  ESI = src string, EDI = dest buffer (FILENAME_LEN)
; ════════════════════════════════════════════════════════════
copyFilename proc
    push ecx
    mov ecx, FILENAME_LEN
    ; zero destination first
    push edi
    mov eax, 0
@@zero:
    mov byte ptr [edi], 0
    inc edi
    loop @@zero
    pop edi
    ; copy until null or limit
    mov ecx, FILENAME_LEN
@@cp:
    mov al, [esi]
    cmp al, 0
    je  @@done
    cmp al, 13      ; CR
    je  @@done
    cmp al, 10      ; LF
    je  @@done
    mov [edi], al
    inc esi
    inc edi
    loop @@cp
@@done:
    pop ecx
    ret
copyFilename endp

; ════════════════════════════════════════════════════════════
;  PROC: printStr  — print null-terminated string at ESI
; ════════════════════════════════════════════════════════════
printStr proc
    push eax
    push ecx
    ; measure length
    mov ecx, 0
    mov edi, esi
@@len:
    cmp byte ptr [edi], 0
    je  @@pr
    inc edi
    inc ecx
    jmp @@len
@@pr:
    cmp ecx, 0
    je  @@done
    invoke WriteConsole, hStdOut, esi, ecx, addr bytesWritten, 0
@@done:
    pop ecx
    pop eax
    ret
printStr endp

; ════════════════════════════════════════════════════════════
;  PROC: printNum  — print DWORD in EAX as decimal
; ════════════════════════════════════════════════════════════
printNum proc
    push eax
    push ebx
    push ecx
    push edx
    push edi

    lea edi, numBuf
    add edi, 15
    mov byte ptr [edi], 0   ; null terminator
    dec edi

    mov ebx, 10
    mov ecx, 0              ; digit count
@@divide:
    xor edx, edx
    div ebx
    add dl, '0'
    mov [edi], dl
    dec edi
    inc ecx
    cmp eax, 0
    jne @@divide

    inc edi                 ; point to first digit
    lea esi, [edi]
    call printStr

    pop edi
    pop edx
    pop ecx
    pop ebx
    pop eax
    ret
printNum endp

; ════════════════════════════════════════════════════════════
;  PROC: printFilename  — print 12-byte filename field at ESI
; ════════════════════════════════════════════════════════════
printFilename proc
    push ecx
    mov ecx, FILENAME_LEN
@@lp:
    mov al, [esi]
    cmp al, 0
    je  @@pad
    invoke WriteConsole, hStdOut, esi, 1, addr bytesWritten, 0
    inc esi
    loop @@lp
    jmp @@done
@@pad:
    ; pad with spaces
    invoke WriteConsole, hStdOut, addr msgSpace, 1, addr bytesWritten, 0
    inc esi
    loop @@pad
@@done:
    pop ecx
    ret
printFilename endp

; ════════════════════════════════════════════════════════════
;  PROC: getInput  — reads line from stdin into inputBuf
;  Returns: EAX = length (excluding CR/LF)
; ════════════════════════════════════════════════════════════
getInput proc
    invoke ReadConsole, hStdIn, addr inputBuf, 254, addr bytesRead, 0
    ; strip trailing CR/LF
    mov eax, bytesRead
    cmp eax, 0
    je  @@done
    dec eax
@@strip:
    cmp eax, 0
    je  @@done
    movzx ecx, byte ptr [inputBuf + eax]
    cmp cl, 13
    je  @@zap
    cmp cl, 10
    je  @@zap
    jmp @@done
@@zap:
    mov byte ptr [inputBuf + eax], 0
    dec eax
    jmp @@strip
@@done:
    ; null-terminate
    inc eax
    mov byte ptr [inputBuf + eax], 0
    mov eax, bytesRead
    ret
getInput endp

; ════════════════════════════════════════════════════════════
;  PROC: createFile_proc
; ════════════════════════════════════════════════════════════
createFile_proc proc
    ; Prompt for filename
    lea esi, msgTab
    call printStr
    lea esi, promptFile
    call printStr
    call getInput

    ; Check if file already exists
    lea esi, inputBuf
    call findFileByName
    cmp eax, -1
    jne @@alreadyExists

    ; Find free directory entry
    call findFreeDirEntry
    cmp eax, -1
    jne @@gotDirEntry
    lea esi, msgDirFull
    call printStr
    ret

@@gotDirEntry:
    mov ebx, eax            ; ebx = dir entry index

    ; Find free data block
    call findFreeBlock
    cmp eax, -1
    jne @@gotBlock
    lea esi, msgDiskFull
    call printStr
    ret

@@gotBlock:
    mov ecx, eax            ; ecx = block number

    ; Fill directory entry
    imul edi, ebx, DIR_ENTRY_SIZE
    add edi, offset dirTable
    mov edx, edi            ; keep base pointer to directory entry

    ; Copy filename
    lea esi, inputBuf
    call copyFilename       ; ESI=src, EDI=dest

    ; Set attribute = 1 (active)
    mov byte ptr [edx + 12], 1

    ; Set start block
    mov word ptr [edx + 14], cx

    ; Set file size = 0
    mov dword ptr [edx + 16], 0

    ; Mark block in FAT as EOF (file allocated, empty)
    mov word ptr [fatTable + ecx * 2], FAT_EOF

    call flushFAT
    call flushDir

    lea esi, msgCreated
    call printStr
    ret

@@alreadyExists:
    lea esi, msgExists
    call printStr
    ret
createFile_proc endp

; ════════════════════════════════════════════════════════════
;  PROC: writeFile_proc
;  Write data to a file (appends new blocks if needed)
; ════════════════════════════════════════════════════════════
writeFile_proc proc
    ; Prompt for filename
    lea esi, msgTab
    call printStr
    lea esi, promptFile
    call printStr
    call getInput

    ; Find file
    lea esi, inputBuf
    call findFileByName
    cmp eax, -1
    je  @@notFound

    mov ebx, eax            ; ebx = dir entry index

    ; Prompt for data
    lea esi, msgTab
    call printStr
    lea esi, promptData
    call printStr

    ; Read data into writeBuf
    invoke ReadConsole, hStdIn, addr writeBuf, BLOCK_SIZE * 8 - 1, addr bytesRead, 0
    ; Strip trailing CRLF from bytesRead
    mov edx, bytesRead
    cmp edx, 0
    je  @@done
    ; Null-terminate
    mov byte ptr [writeBuf + edx], 0

    ; Find the last block in file's FAT chain
    mov eax, ebx
    imul eax, eax, DIR_ENTRY_SIZE
    movzx esi, word ptr [dirTable + eax + 14]  ; startBlock
    mov ecx, esi            ; current block

    ; Walk to end of chain
@@walkChain:
    movzx eax, word ptr [fatTable + ecx * 2]
    cmp ax, FAT_EOF
    je  @@atEnd
    cmp ax, FAT_FREE
    je  @@atEnd
    mov ecx, eax
    jmp @@walkChain

@@atEnd:
    ; ecx = last block in chain; write data block by block
    mov esi, 0              ; offset into writeBuf
    mov edi, ecx            ; current FAT block to write into

@@writeLoop:
    cmp edx, 0
    jle @@writeFinish

    ; How many bytes for this block?
    mov eax, edx
    cmp eax, BLOCK_SIZE
    jle @@useAll
    mov eax, BLOCK_SIZE
@@useAll:

    ; Write block
    push eax                ; bytes to write this block
    imul ecx, edi, BLOCK_SIZE
    add ecx, offset virtualDisk ; ecx = start of block in virtual disk

@@blockCopy:
    cmp eax, 0
    jle @@blockDone
    push eax
    mov al, [writeBuf + esi]
    mov [ecx], al
    pop eax
    inc esi
    inc ecx
    dec edx                 ; decrement total bytes remaining
    dec eax                 ; decrement bytes for this block
    jmp @@blockCopy
@@blockDone:
    pop eax

    ; Check if more data remains and allocate next block
    cmp edx, 0
    jle @@writeFinish

    ; Find next free block
    push ebx
    push edx
    push esi
    push edi
    call findFreeBlock
    pop edi
    pop esi
    pop edx
    pop ebx

    cmp eax, -1
    je  @@diskFull

    ; Link current block to new block in FAT
    mov word ptr [fatTable + edi * 2], ax
    mov edi, eax            ; advance to new block
    mov word ptr [fatTable + edi * 2], FAT_EOF
    jmp @@writeLoop

@@diskFull:
    lea esi, msgDiskFull
    call printStr
    jmp @@writeFinish

@@writeFinish:
    ; Update file size in directory
    mov eax, ebx
    imul eax, eax, DIR_ENTRY_SIZE
    mov ecx, bytesRead
    add dword ptr [dirTable + eax + 16], ecx

    call flushFAT
    call flushDir
    jmp @@done

@@notFound:
    lea esi, msgNotFound
    call printStr
@@done:
    ret
writeFile_proc endp

; ════════════════════════════════════════════════════════════
;  PROC: readFile_proc
;  Read and display file content
; ════════════════════════════════════════════════════════════
readFile_proc proc
    lea esi, msgTab
    call printStr
    lea esi, promptFile
    call printStr
    call getInput

    lea esi, inputBuf
    call findFileByName
    cmp eax, -1
    je  @@notFound

    mov ebx, eax
    imul eax, eax, DIR_ENTRY_SIZE
    mov edx, dword ptr [dirTable + eax + 16]  ; fileSize
    cmp edx, 0
    je  @@empty

    lea esi, msgReadHdr
    call printStr

    ; Walk FAT chain and print each block
    ; recalculate offset for safety or use previous eax
    mov eax, ebx
    imul eax, eax, DIR_ENTRY_SIZE
    movzx edi, word ptr [dirTable + eax + 14]  ; startBlock
    mov esi, 0              ; total bytes printed

@@readLoop:
    cmp edi, FAT_EOF
    je  @@readDone
    cmp edi, FAT_FREE
    je  @@readDone

    ; Print bytes from this block (up to BLOCK_SIZE or remaining)
    mov ecx, BLOCK_SIZE
    cmp esi, edx
    jge @@readDone          ; already printed all

    ; bytes remaining
    mov eax, edx
    sub eax, esi
    cmp eax, ecx
    jge @@fullBlock
    mov ecx, eax
@@fullBlock:
    ; Output ecx bytes from virtualDisk[edi*BLOCK_SIZE]
    push ecx
    imul eax, edi, BLOCK_SIZE
    add eax, offset virtualDisk
    invoke WriteConsole, hStdOut, eax, ecx, addr bytesWritten, 0
    pop ecx
    add esi, ecx

    ; Advance to next block in chain
    movzx edi, word ptr [fatTable + edi * 2]
    jmp @@readLoop

@@readDone:
    lea esi, msgNewline
    call printStr
    lea esi, msgReadEnd
    call printStr
    ret

@@empty:
    lea esi, msgNoData
    call printStr
    ret

@@notFound:
    lea esi, msgNotFound
    call printStr
    ret
readFile_proc endp

; ════════════════════════════════════════════════════════════
;  PROC: deleteFile_proc
;  Mark file as deleted, free FAT chain
; ════════════════════════════════════════════════════════════
deleteFile_proc proc
    lea esi, msgTab
    call printStr
    lea esi, promptFile
    call printStr
    call getInput

    lea esi, inputBuf
    call findFileByName
    cmp eax, -1
    je  @@notFound

    mov ebx, eax

    ; Walk FAT chain and mark all blocks free
    imul eax, ebx, DIR_ENTRY_SIZE
    movzx edi, word ptr [dirTable + eax + 14]  ; startBlock

@@freeChain:
    cmp edi, FAT_EOF
    je  @@chainDone
    cmp edi, FAT_FREE
    je  @@chainDone
    cmp edi, FAT_RESERVED
    je  @@chainDone

    ; Get next before clearing
    movzx ecx, word ptr [fatTable + edi * 2]

    ; Clear this block's FAT entry
    mov word ptr [fatTable + edi * 2], FAT_FREE

    ; Zero out the block in virtual disk
    push ecx
    imul eax, edi, BLOCK_SIZE
    lea ecx, virtualDisk
    add ecx, eax
    push edi
    mov edi, ecx
    mov ecx, BLOCK_SIZE
    xor al, al
    rep stosb
    pop edi
    pop ecx

    mov edi, ecx
    jmp @@freeChain

@@chainDone:
    ; Mark dir entry as deleted (attribute = 2)
    mov eax, ebx
    imul eax, eax, DIR_ENTRY_SIZE
    mov byte ptr [dirTable + eax + 12], 2

    call flushFAT
    call flushDir

    lea esi, msgDeleted
    call printStr
    ret

@@notFound:
    lea esi, msgNotFound
    call printStr
    ret
deleteFile_proc endp

; ════════════════════════════════════════════════════════════
;  PROC: searchFile_proc
; ════════════════════════════════════════════════════════════
searchFile_proc proc
    lea esi, msgTab
    call printStr
    lea esi, promptFile
    call printStr
    call getInput

    lea esi, inputBuf
    call findFileByName
    cmp eax, -1
    je  @@notFound

    mov ebx, eax

    lea esi, msgFound
    call printStr

    mov eax, ebx
    imul eax, eax, DIR_ENTRY_SIZE
    movzx eax, word ptr [dirTable + eax + 14]
    call printNum

    lea esi, msgSizeLabel
    call printStr

    mov eax, ebx
    imul eax, eax, DIR_ENTRY_SIZE
    mov eax, dword ptr [dirTable + eax + 16]
    call printNum

    lea esi, msgNewline
    call printStr
    ret

@@notFound:
    lea esi, msgSearchNo
    call printStr
    ret
searchFile_proc endp

; ════════════════════════════════════════════════════════════
;  PROC: listDir_proc
;  List all active files in directory
; ════════════════════════════════════════════════════════════
listDir_proc proc
    lea esi, msgDirHdr
    call printStr

    mov ecx, 0
    mov ebx, 0              ; file count

@@loop:
    cmp ecx, MAX_FILES
    jge @@done

    push ecx
    imul ecx, ecx, DIR_ENTRY_SIZE
    movzx eax, byte ptr [dirTable + ecx + 12]
    pop ecx
    cmp al, 1               ; active file?
    jne @@skip

    inc ebx

    ; Print "  "
    lea esi, msgTab
    call printStr

    ; Print filename (12 bytes)
    imul edi, ecx, DIR_ENTRY_SIZE
    add edi, offset dirTable
    mov esi, edi
    call printFilename

    ; Print file size
    lea esi, msgSpace
    call printStr

    push ecx
    imul ecx, ecx, DIR_ENTRY_SIZE
    mov eax, dword ptr [dirTable + ecx + 16]
    pop ecx
    call printNum

    ; Print "  blk:"
    lea esi, msgColon
    call printStr

    push ecx
    imul ecx, ecx, DIR_ENTRY_SIZE
    movzx eax, word ptr [dirTable + ecx + 14]
    pop ecx
    call printNum

    lea esi, msgNewline
    call printStr

@@skip:
    inc ecx
    jmp @@loop

@@done:
    cmp ebx, 0
    jne @@noEmpty
    lea esi, msgDirEmpty
    call printStr
@@noEmpty:
    ret
listDir_proc endp

; ════════════════════════════════════════════════════════════
;  PROC: diskStatus_proc
;  Display block map and free/used counts
; ════════════════════════════════════════════════════════════
diskStatus_proc proc
    lea esi, msgStatusHdr
    call printStr

    mov ecx, 0
    mov ebx, 0              ; free count
    mov edx, 0              ; used count

@@loop:
    cmp ecx, NUM_BLOCKS
    jge @@printCounts

    movzx eax, word ptr [fatTable + ecx * 2]

    cmp ax, FAT_RESERVED
    je  @@reserved
    cmp ax, FAT_FREE
    je  @@free

    ; Used
    inc edx
    lea esi, msgBlockU
    call printStr
    jmp @@next

@@free:
    inc ebx
    lea esi, msgBlockF
    call printStr
    jmp @@next

@@reserved:
    lea esi, msgBlockR
    call printStr

@@next:
    inc ecx
    ; newline every 16 blocks
    test ecx, 0Fh
    jnz @@loop
    lea esi, msgNewline
    call printStr
    lea esi, msgTab
    call printStr
    jmp @@loop

@@printCounts:
    lea esi, msgNewline
    call printStr

    lea esi, msgFreeBlocks
    call printStr
    mov eax, ebx
    call printNum

    lea esi, msgNewline
    call printStr

    lea esi, msgUsedBlocks
    call printStr
    mov eax, edx
    call printNum

    lea esi, msgNewline
    call printStr

    lea esi, msgTotalKB
    call printStr
    ret
diskStatus_proc endp

; ════════════════════════════════════════════════════════════
;  PROC: formatDisk_proc
;  Zero out entire virtual disk, reset FAT and directory
; ════════════════════════════════════════════════════════════
formatDisk_proc proc
    ; Zero virtual disk
    lea edi, virtualDisk
    mov ecx, DISK_SIZE
    xor al, al
    rep stosb

    ; Zero FAT mirror
    lea edi, fatTable
    mov ecx, NUM_BLOCKS
    xor ax, ax
    rep stosw

    ; Zero directory
    lea edi, dirTable
    mov ecx, MAX_FILES * DIR_ENTRY_SIZE
    xor al, al
    rep stosb

    ; Re-mark reserved blocks
    call initDisk

    lea esi, msgFormatted
    call printStr
    ret
formatDisk_proc endp

end start
