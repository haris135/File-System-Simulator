# FAT File System Simulator (x86 MASM)

A menu-driven file system simulator written in 32-bit x86 assembly (MASM32) for the Windows console. It simulates a small FAT-style file system on a 4 KB virtual disk held in memory.

## Features

- **Create** a file
- **Write** data to a file (allocates and chains new blocks as needed)
- **Read** a file by following its FAT chain
- **Delete** a file (frees its block chain and zeroes the blocks)
- **Search** for a file (shows its start block and size)
- **Directory listing** with name, size and start block
- **Disk status** block map (`F` = free, `U` = used, `R` = reserved) with free/used counts
- **Format** the disk

## Disk Layout

| Property        | Value                         |
|-----------------|-------------------------------|
| Disk size       | 4096 bytes (4 KB)             |
| Block size      | 128 bytes                     |
| Total blocks    | 32                            |
| Max files       | 16                            |
| Filename length | 12 characters (8.3 style)     |
| FAT entry size  | 16-bit (`0000h` free, `FFFFh` EOF, `FFFEh` reserved) |
| Directory entry | 32 bytes                      |

Each directory entry stores the filename, an attribute byte (0 = free, 1 = file, 2 = deleted), the start block and the file size.

## Requirements

- Windows
- [MASM32 SDK](https://www.masm32.com/) installed at `C:\masm32`

## Build and Run

```bat
build.bat filesystem_sim
```

`build.bat` assembles with `ml.exe`, links with `link.exe` as a console app and then runs `filesystem_sim.exe`.

To build manually:

```bat
C:\masm32\bin\ml.exe /c /coff /Cp /I"C:\masm32\include" filesystem_sim.asm
C:\masm32\bin\link.exe /SUBSYSTEM:CONSOLE /LIBPATH:"C:\masm32\lib" filesystem_sim.obj
```

## Usage

```
  [1] Create File       [5] Search File
  [2] Write to File     [6] Directory List
  [3] Read File         [7] Disk Status
  [4] Delete File       [8] Format Disk
  [0] Exit
```

Enter a number, then follow the prompts for the filename and data.

## Project Structure

```
filesystem_sim.asm   # Source code
build.bat            # Build-and-run script
```

## License

MIT
