import Foundation

// A comma-separated table as Google Sheets exports it (RFC 4180): rows of cells.
// Rules:
// - A cell that starts with a quote is quoted: it may hold commas, line breaks (\n, \r\n kept as written) and
//   doubled quotes ("" = one "). Text after its closing quote, up to the next comma, is kept as plain text.
// - A quote in the middle of an unquoted cell is plain text.
// - Rows end at \n, \r\n or a lone \r. Rows may have different lengths (no padding).
// - Blank lines are skipped (as the desktop's csv reader does); a row of only commas is a row of empty cells.
// - A leading UTF-8 byte order mark is dropped. An unclosed quote runs to the end of the text.
// Works on UTF-8 bytes (quotes, commas and line breaks are ASCII), so a 1 MB sheet parses quickly.
enum CSVTable {
    static func parse(_ text: String) -> [[String]] {
        parse(Data(text.utf8))
    }

    static func parse(_ data: Data) -> [[String]] {
        let bytes = [UInt8](data)
        let count = bytes.count
        let quote: UInt8 = 0x22, comma: UInt8 = 0x2C, cr: UInt8 = 0x0D, lf: UInt8 = 0x0A

        var rows: [[String]] = []
        var row: [String] = []
        var cell: [UInt8] = []
        var inQuotes = false
        var atCellStart = true     // nothing of the current cell read yet
        var rowHasContent = false  // the current line has a comma, a quote or text

        var index = 0
        if count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { index = 3 }

        func endCell() {
            row.append(String(decoding: cell, as: UTF8.self))
            cell.removeAll(keepingCapacity: true)
            atCellStart = true
        }
        func endRow() {
            if rowHasContent {
                endCell()
                rows.append(row)
            }
            row = []
            cell.removeAll(keepingCapacity: true)
            atCellStart = true
            rowHasContent = false
        }

        while index < count {
            let byte = bytes[index]
            if inQuotes {
                if byte == quote {
                    if index + 1 < count, bytes[index + 1] == quote {
                        cell.append(quote)
                        index += 2
                        continue
                    }
                    inQuotes = false
                } else {
                    cell.append(byte)
                }
                index += 1
                continue
            }
            if byte == quote && atCellStart {
                inQuotes = true
                atCellStart = false
                rowHasContent = true
            } else if byte == comma {
                endCell()
                rowHasContent = true
            } else if byte == lf || byte == cr {
                if byte == cr, index + 1 < count, bytes[index + 1] == lf { index += 1 }
                endRow()
            } else {
                cell.append(byte)
                atCellStart = false
                rowHasContent = true
            }
            index += 1
        }
        endRow()
        return rows
    }
}
