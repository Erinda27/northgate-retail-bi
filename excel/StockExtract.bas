' =============================================================================
' Module      : StockExtract.bas
' Project     : Northgate Retail BI
' Author      : Erinder Simakaj
' Description : VBA module that produces a validated Monday stock extract
'               worksheet for the Oracle RETAIL_DW warehouse feed.
'
' Design decisions:
'   - Oracle password is NEVER hardcoded. It is read from the Windows
'     environment variable RETAIL_DW_PWD at runtime. If that variable is
'     absent the macro aborts with an informative error message.
'   - The extract date is forced to the most recent Monday. Any other date
'     is rejected and the user is prompted to correct it.
'   - Negative QTY_ADJUST values (returns/shrinkage) are permitted, but
'     the total on-hand cannot fall below 0. Rows that would create a
'     negative on-hand are highlighted in red and must be resolved.
'   - SKU and Store codes are validated against the reference lists embedded
'     in the SKUS and STORES named worksheets (maintained by the BI team).
'   - The completed file is saved as a date-stamped CSV for downstream
'     Oracle SQL*Loader processing.
'
' Prerequisites:
'   - Microsoft ActiveX Data Objects 6.1 reference enabled
'     (Tools > References > Microsoft ActiveX Data Objects 6.1 Library)
'   - Windows environment variable RETAIL_DW_PWD set to the RETAIL_DW password
'   - Named worksheets: EXTRACT, SKUS, STORES (see sheet setup comments below)
'
' Usage: Run the StockExtract macro from the Developer ribbon.
' =============================================================================

Option Explicit

' ---------------------------------------------------------------------------
' Constants
' ---------------------------------------------------------------------------
Private Const CONN_STRING_TEMPLATE As String = _
    "Provider=OraOLEDB.Oracle;" & _
    "Data Source=(DESCRIPTION=(ADDRESS=(PROTOCOL=TCP)(HOST=localhost)(PORT=1521))" & _
    "(CONNECT_DATA=(SERVICE_NAME=FREEPDB1)));" & _
    "User Id=RETAIL_DW;Password=##PWD##;"

Private Const EXTRACT_SHEET  As String = "EXTRACT"
Private Const SKUS_SHEET     As String = "SKUS"
Private Const STORES_SHEET   As String = "STORES"
Private Const DATA_START_ROW As Long   = 2       ' Row 1 is the header

' ---------------------------------------------------------------------------
' Public entry point
' ---------------------------------------------------------------------------
Public Sub StockExtract()

    Dim wsExtract As Worksheet
    Dim wsSkus    As Worksheet
    Dim wsStores  As Worksheet
    Dim extractDate As Date
    Dim pwd       As String
    Dim lastRow   As Long
    Dim i         As Long
    Dim errCount  As Long

    ' ── Retrieve password from environment ──────────────────────────────────
    pwd = Environ("RETAIL_DW_PWD")
    If Len(Trim(pwd)) = 0 Then
        MsgBox "Environment variable RETAIL_DW_PWD is not set." & vbCrLf & _
               "Set it via System Properties > Environment Variables and restart Excel.", _
               vbCritical, "Missing Credential"
        Exit Sub
    End If

    ' ── Locate worksheets ───────────────────────────────────────────────────
    On Error GoTo SheetMissing
    Set wsExtract = ThisWorkbook.Worksheets(EXTRACT_SHEET)
    Set wsSkus    = ThisWorkbook.Worksheets(SKUS_SHEET)
    Set wsStores  = ThisWorkbook.Worksheets(STORES_SHEET)
    On Error GoTo 0

    ' ── Validate extract date in cell B1 ────────────────────────────────────
    If Not IsDate(wsExtract.Range("B1").Value) Then
        MsgBox "Cell B1 on the EXTRACT sheet must contain the extract date.", _
               vbExclamation, "Invalid Date"
        Exit Sub
    End If
    extractDate = CDate(wsExtract.Range("B1").Value)

    ' Force date to the most recent Monday (Weekday: Sun=1, Mon=2 … Sat=7)
    Dim dayOffset As Integer
    dayOffset = Weekday(extractDate, vbSunday) - 2  ' 0 on Monday
    If dayOffset < 0 Then dayOffset = dayOffset + 7
    If dayOffset > 0 Then
        Dim correctedDate As Date
        correctedDate = extractDate - dayOffset
        Dim resp As VbMsgBoxResult
        resp = MsgBox("The selected date is not a Monday." & vbCrLf & _
                      "The extract date will be adjusted to " & Format(correctedDate, "DD-MMM-YYYY") & " (Monday)." & vbCrLf & vbCrLf & _
                      "Continue?", vbYesNo Or vbQuestion, "Date Adjusted")
        If resp = vbNo Then Exit Sub
        extractDate = correctedDate
        wsExtract.Range("B1").Value = extractDate
    End If

    ' ── Build reference collections ─────────────────────────────────────────
    Dim validSkus   As Collection
    Dim validStores As Collection
    Set validSkus   = LoadColumnAsCollection(wsSkus, 1)    ' Column A
    Set validStores = LoadColumnAsCollection(wsStores, 1)  ' Column A

    ' ── Validate data rows ──────────────────────────────────────────────────
    lastRow  = LastUsedRow(wsExtract)
    errCount = 0

    Dim skuCol       As Long: skuCol       = 1   ' A: SKU
    Dim storeCol     As Long: storeCol     = 2   ' B: STORE_CODE
    Dim qtyAdjCol    As Long: qtyAdjCol    = 3   ' C: QTY_ADJUST
    Dim onHandCol    As Long: onHandCol    = 4   ' D: CLOSING_ON_HAND

    ' Clear previous validation colouring
    wsExtract.Range(wsExtract.Cells(DATA_START_ROW, 1), _
                    wsExtract.Cells(lastRow, onHandCol)).Interior.ColorIndex = xlNone

    For i = DATA_START_ROW To lastRow

        Dim sku       As String
        Dim storeCode As String
        Dim qtyAdj    As Long
        Dim onHand    As Long
        Dim rowOk     As Boolean

        sku       = Trim(CStr(wsExtract.Cells(i, skuCol).Value))
        storeCode = Trim(CStr(wsExtract.Cells(i, storeCol).Value))
        rowOk     = True

        ' Validate SKU
        If Not CollectionContains(validSkus, sku) Then
            wsExtract.Cells(i, skuCol).Interior.Color = RGB(255, 200, 200)
            rowOk = False
        End If

        ' Validate Store Code
        If Not CollectionContains(validStores, storeCode) Then
            wsExtract.Cells(i, storeCol).Interior.Color = RGB(255, 200, 200)
            rowOk = False
        End If

        ' Validate QTY_ADJUST is numeric
        If Not IsNumeric(wsExtract.Cells(i, qtyAdjCol).Value) Then
            wsExtract.Cells(i, qtyAdjCol).Interior.Color = RGB(255, 200, 200)
            rowOk = False
        Else
            qtyAdj = CLng(wsExtract.Cells(i, qtyAdjCol).Value)
        End If

        ' Validate CLOSING_ON_HAND is numeric and >= 0
        If Not IsNumeric(wsExtract.Cells(i, onHandCol).Value) Then
            wsExtract.Cells(i, onHandCol).Interior.Color = RGB(255, 200, 200)
            rowOk = False
        Else
            onHand = CLng(wsExtract.Cells(i, onHandCol).Value)
            If onHand < 0 Then
                wsExtract.Cells(i, onHandCol).Interior.Color = RGB(255, 100, 100)
                rowOk = False
            End If
        End If

        If Not rowOk Then errCount = errCount + 1

    Next i

    If errCount > 0 Then
        MsgBox errCount & " row(s) have validation errors (highlighted in red)." & vbCrLf & _
               "Correct the highlighted cells before exporting.", _
               vbExclamation, "Validation Errors"
        Exit Sub
    End If

    ' ── Export to CSV ────────────────────────────────────────────────────────
    Dim csvPath As String
    csvPath = ThisWorkbook.Path & "\stock_extract_" & _
              Format(extractDate, "YYYY-MM-DD") & ".csv"

    Dim fileNum As Integer
    fileNum = FreeFile

    Open csvPath For Output As #fileNum

    ' Header row
    Print #fileNum, "SNAPSHOT_DATE,SKU,STORE_CODE,QTY_ADJUST,CLOSING_ON_HAND"

    For i = DATA_START_ROW To lastRow
        Print #fileNum, _
            Format(extractDate, "DD-MON-YYYY") & "," & _
            Trim(CStr(wsExtract.Cells(i, skuCol).Value)) & "," & _
            Trim(CStr(wsExtract.Cells(i, storeCol).Value)) & "," & _
            CStr(wsExtract.Cells(i, qtyAdjCol).Value) & "," & _
            CStr(wsExtract.Cells(i, onHandCol).Value)
    Next i

    Close #fileNum

    MsgBox "Export successful." & vbCrLf & _
           lastRow - DATA_START_ROW + 1 & " rows written to:" & vbCrLf & _
           csvPath, vbInformation, "Export Complete"

    Exit Sub

' ── Error handlers ──────────────────────────────────────────────────────────
SheetMissing:
    MsgBox "Required worksheet not found. Expected sheets: " & _
           EXTRACT_SHEET & ", " & SKUS_SHEET & ", " & STORES_SHEET, _
           vbCritical, "Sheet Missing"
    Exit Sub

End Sub

' ---------------------------------------------------------------------------
' Helper: load a worksheet column (skipping header) into a Collection
' ---------------------------------------------------------------------------
Private Function LoadColumnAsCollection(ws As Worksheet, colIndex As Long) As Collection
    Dim coll  As New Collection
    Dim r     As Long
    Dim last  As Long

    last = ws.Cells(ws.Rows.Count, colIndex).End(xlUp).Row
    For r = 2 To last    ' Row 1 = header
        Dim val As String
        val = Trim(CStr(ws.Cells(r, colIndex).Value))
        If Len(val) > 0 Then
            On Error Resume Next
            coll.Add val, val    ' Key = value prevents duplicates
            On Error GoTo 0
        End If
    Next r
    Set LoadColumnAsCollection = coll
End Function

' ---------------------------------------------------------------------------
' Helper: test whether a Collection contains a string key
' ---------------------------------------------------------------------------
Private Function CollectionContains(coll As Collection, key As String) As Boolean
    Dim tmp As String
    On Error Resume Next
    tmp = coll(key)
    CollectionContains = (Err.Number = 0)
    On Error GoTo 0
End Function

' ---------------------------------------------------------------------------
' Helper: find the last used row in column A of a worksheet
' ---------------------------------------------------------------------------
Private Function LastUsedRow(ws As Worksheet) As Long
    LastUsedRow = ws.Cells(ws.Rows.Count, 1).End(xlUp).Row
End Function
