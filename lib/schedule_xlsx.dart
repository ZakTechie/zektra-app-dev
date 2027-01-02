import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// بيبني ملف xlsx بنفس شكل شاشة الجدول (من اليمين للشمال + الألوان + اللوجوهات).
/// مكتوب يدوي لأن مكتبة excel مش بتدعم الصور ولا اتجاه اليمين لليسار بالشكل المطلوب.

/// محاضرة جوه خانة: [المادة، النوع والمجموعة، القاعة]
typedef XlsxSlot = List<String>;

class XlsxRow {
  final String time;
  final List<List<XlsxSlot>> days; // 6 أيام
  const XlsxRow(this.time, this.days);
}

// أرقام الستايلات (نفس ترتيب cellXfs تحت)
const _sTitleEn = 1, _sSubEn = 2, _sTitleAr = 3, _sName = 4, _sInfo = 5;
const _sHead = 6, _sTime = 7, _sCell = 8, _sEmpty = 9;
const _sSignLabel = 10, _sSignName = 11, _sNote = 12;

const _cols = ['A', 'B', 'C', 'D', 'E', 'F', 'G'];
const _timeWidth = 18.0, _dayWidth = 19.6;

String _esc(String s) => s
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _run(String text, double size, String color, bool bold) =>
    '<r><rPr>${bold ? '<b/>' : ''}<sz val="$size"/><color rgb="$color"/>'
    '<rFont val="Arial"/></rPr><t xml:space="preserve">${_esc(text)}</t></r>';

Uint8List buildScheduleXlsx({
  required String titleEn,
  required String termEn,
  required String titleAr,
  required String nameLine,
  required String infoLine,
  required List<String> dayNames,
  required List<XlsxRow> rows,
  required String emptyNote,
  Uint8List? rightLogo,
  Uint8List? leftLogo,
  List<List<String>> signatures = const [], // [الوظيفة، الاسم] من اليمين للشمال
}) {
  final xmlRows = StringBuffer();
  final merges = <String>[];
  var r = 0;

  String cell(int col, int style, String text) =>
      '<c r="${_cols[col]}$r" s="$style" t="inlineStr"><is>'
      '<t xml:space="preserve">${_esc(text)}</t></is></c>';

  void addRow(double height, String cells) {
    xmlRows.write(
        '<row r="$r" ht="$height" customHeight="1">$cells</row>');
  }

  void full(double height, int style, String text) {
    r++;
    addRow(height,
        cell(0, style, text) + [for (var c = 1; c < 7; c++) cell(c, style, '')].join());
    merges.add('A$r:G$r');
  }

  // صف اللوجوهات ثم العناوين
  r++;
  addRow(38, '');
  full(18, _sTitleEn, titleEn);
  full(16, _sSubEn, termEn);
  full(20, _sTitleAr, titleAr);
  full(20, _sName, nameLine);
  full(16, _sInfo, infoLine);
  r++;
  addRow(8, '');

  if (rows.isEmpty) {
    full(40, _sNote, emptyNote);
  } else {
    r++;
    addRow(51, [
      cell(0, _sHead, 'Time'),
      for (var d = 0; d < 6; d++) cell(d + 1, _sHead, dayNames[d]),
    ].join());

    for (final row in rows) {
      r++;
      var maxLines = 0;
      final cells = StringBuffer(cell(0, _sTime, row.time));
      for (var d = 0; d < 6; d++) {
        final slots = row.days[d];
        if (slots.isEmpty) {
          cells.write(cell(d + 1, _sEmpty, '—'));
          continue;
        }
        var lines = slots.length - 1; // سطر فاضي بين المحاضرات
        final rich = StringBuffer();
        for (var i = 0; i < slots.length; i++) {
          final s = slots[i];
          for (final part in s) {
            lines += (part.length / 18).ceil().clamp(1, 6).toInt();
          }
          if (i > 0) rich.write(_run('\n\n', 5, 'FF000000', false));
          rich
            ..write(_run('${s[0]}\n', 9.5, 'FF000000', true))
            ..write(_run('${s[1]}\n', 8.5, 'FF475569', false))
            ..write(_run(s[2], 8.5, 'FF000000', true));
        }
        if (lines > maxLines) maxLines = lines;
        cells.write('<c r="${_cols[d + 1]}$r" s="$_sCell" t="inlineStr">'
            '<is>$rich</is></c>');
      }
      final height = maxLines * 12.5 + 10;
      addRow(height < 51 ? 51 : (height > 409 ? 409 : height), cells.toString());
    }
  }

  if (signatures.length == 2) {
    r++;
    addRow(12, '');
    for (final (i, style) in [(0, _sSignLabel), (1, _sSignName)]) {
      r++;
      addRow(
          18,
          cell(0, style, signatures[0][i]) +
              cell(1, style, '') +
              cell(5, style, signatures[1][i]) +
              cell(6, style, ''));
      merges
        ..add('A$r:B$r')
        ..add('F$r:G$r');
    }
  }

  // اللوجوهات: العمود A على اليمين لأن الشيت RTL
  final anchors = StringBuffer();
  final rels = StringBuffer();
  final media = <String, Uint8List>{};
  var n = 0;
  void addLogo(Uint8List? bytes, int col, bool outerLeft) {
    if (bytes == null) return;
    n++;
    final isPng = bytes.length > 4 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final file = 'image$n.${isPng ? 'png' : 'jpeg'}';
    media[file] = bytes;
    const h = 44; // نفس ارتفاع اللوجو في الشاشة
    final size = _imageSize(bytes);
    final w = size == null ? h : (h * size.$1 / size.$2).round();
    final colPx = ((col == 0 ? _timeWidth : _dayWidth) * 7 + 5).round();
    final off = outerLeft && colPx > w + 4 ? colPx - w - 4 : 4;
    anchors.write('<xdr:oneCellAnchor>'
        '<xdr:from><xdr:col>$col</xdr:col><xdr:colOff>${off * 9525}</xdr:colOff>'
        '<xdr:row>0</xdr:row><xdr:rowOff>19050</xdr:rowOff></xdr:from>'
        '<xdr:ext cx="${w * 9525}" cy="${h * 9525}"/>'
        '<xdr:pic><xdr:nvPicPr><xdr:cNvPr id="${n + 1}" name="Logo $n"/>'
        '<xdr:cNvPicPr/></xdr:nvPicPr>'
        '<xdr:blipFill><a:blip r:embed="rId$n"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
        '<xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr>'
        '</xdr:pic><xdr:clientData/></xdr:oneCellAnchor>');
    rels.write('<Relationship Id="rId$n" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
        'Target="../media/$file"/>');
  }

  addLogo(rightLogo, 0, false);
  addLogo(leftLogo, 6, true);
  final hasImages = n > 0;

  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const relNs =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const pkgRel =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  const ct = 'application/vnd.openxmlformats-officedocument';

  final sheet = '$head<worksheet xmlns="$main" xmlns:r="$relNs">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
      '<sheetViews><sheetView workbookViewId="0" rightToLeft="1" showGridLines="0"/></sheetViews>'
      '<sheetFormatPr defaultRowHeight="15"/>'
      '<cols><col min="1" max="1" width="$_timeWidth" customWidth="1"/>'
      '<col min="2" max="7" width="$_dayWidth" customWidth="1"/></cols>'
      '<sheetData>$xmlRows</sheetData>'
      '<mergeCells count="${merges.length}">'
      '${merges.map((m) => '<mergeCell ref="$m"/>').join()}</mergeCells>'
      '<printOptions horizontalCentered="1"/>'
      '<pageMargins left="0.3" right="0.3" top="0.3" bottom="0.3" header="0" footer="0"/>'
      '<pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="1"/>'
      '${hasImages ? '<drawing r:id="rId1"/>' : ''}'
      '</worksheet>';

  String font(double size, String color, [bool bold = false]) =>
      '<font>${bold ? '<b/>' : ''}<sz val="$size"/><color rgb="$color"/><name val="Arial"/></font>';

  // readingOrder: 1 = من الشمال (إنجليزي)، 2 = من اليمين (عربي)
  String xf(int font, int fill, int border, int order) =>
      '<xf numFmtId="0" fontId="$font" fillId="$fill" borderId="$border" xfId="0" '
      'applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
      '<alignment horizontal="center" vertical="center" wrapText="1" readingOrder="$order"/></xf>';

  final fonts = [
    font(11, 'FF000000'), // 0
    font(13, 'FF000000', true), // 1
    font(11.5, 'FF334155'), // 2
    font(13.5, 'FF000000', true), // 3
    font(13.5, 'FF1A237E', true), // 4
    font(10.5, 'FF64748B'), // 5
    font(10.5, 'FF000000', true), // 6
    font(9.5, 'FF000000', true), // 7
    font(11, 'FFCBD5E1'), // 8
    font(11.5, 'FF000000', true), // 9
    font(11.5, 'FF000000'), // 10
  ];
  final xfs = [
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>',
    xf(1, 0, 0, 1), // titleEn
    xf(2, 0, 0, 1), // subEn
    xf(3, 0, 0, 2), // titleAr
    xf(4, 0, 0, 2), // name
    xf(5, 0, 0, 2), // info
    xf(6, 2, 1, 1), // head
    xf(7, 2, 1, 1), // time
    xf(0, 0, 1, 1), // cell
    xf(8, 0, 1, 1), // empty
    xf(9, 0, 0, 2), // signLabel
    xf(10, 0, 0, 2), // signName
    xf(5, 0, 0, 2), // note
  ];
  const side = 'style="thin"><color rgb="FF94A3B8"/>';
  final styles = '$head<styleSheet xmlns="$main">'
      '<fonts count="${fonts.length}">${fonts.join()}</fonts>'
      '<fills count="3"><fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF9DC3E6"/>'
      '<bgColor indexed="64"/></patternFill></fill></fills>'
      '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border><left $side</left><right $side</right><top $side</top>'
      '<bottom $side</bottom><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="${xfs.length}">${xfs.join()}</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  final parts = <String, String>{
    '[Content_Types].xml':
        '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
            '<Default Extension="xml" ContentType="application/xml"/>'
            '<Default Extension="png" ContentType="image/png"/>'
            '<Default Extension="jpeg" ContentType="image/jpeg"/>'
            '<Override PartName="/xl/workbook.xml" ContentType="$ct.spreadsheetml.sheet.main+xml"/>'
            '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$ct.spreadsheetml.worksheet+xml"/>'
            '<Override PartName="/xl/styles.xml" ContentType="$ct.spreadsheetml.styles+xml"/>'
            '${hasImages ? '<Override PartName="/xl/drawings/drawing1.xml" ContentType="$ct.drawing+xml"/>' : ''}'
            '</Types>',
    '_rels/.rels': '$head<Relationships xmlns="$pkgRel">'
        '<Relationship Id="rId1" Type="$relNs/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml': '$head<workbook xmlns="$main" xmlns:r="$relNs">'
        '<sheets><sheet name="Schedule" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '$head<Relationships xmlns="$pkgRel">'
        '<Relationship Id="rId1" Type="$relNs/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="$relNs/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml': styles,
    'xl/worksheets/sheet1.xml': sheet,
    if (hasImages) ...{
      'xl/worksheets/_rels/sheet1.xml.rels': '$head<Relationships xmlns="$pkgRel">'
          '<Relationship Id="rId1" Type="$relNs/drawing" Target="../drawings/drawing1.xml"/>'
          '</Relationships>',
      'xl/drawings/drawing1.xml': '$head<xdr:wsDr '
          'xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" '
          'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:r="$relNs">$anchors</xdr:wsDr>',
      'xl/drawings/_rels/drawing1.xml.rels':
          '$head<Relationships xmlns="$pkgRel">$rels</Relationships>',
    },
  };

  final archive = Archive();
  void add(String path, List<int> bytes) =>
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
  parts.forEach((path, xml) => add(path, utf8.encode(xml)));
  media.forEach((file, bytes) => add('xl/media/$file', bytes));

  final List<int>? out = ZipEncoder().encode(archive);
  return Uint8List.fromList(out ?? const []);
}

/// (العرض، الارتفاع) لصورة PNG أو JPEG
(int, int)? _imageSize(Uint8List b) {
  final d = ByteData.sublistView(b);
  if (b.length > 24 && b[0] == 0x89 && b[1] == 0x50) {
    return (d.getUint32(16), d.getUint32(20));
  }
  var i = 2;
  while (i + 9 < b.length && b[i] == 0xFF) {
    final m = b[i + 1];
    if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
      return (d.getUint16(i + 7), d.getUint16(i + 5));
    }
    i += 2 + d.getUint16(i + 2);
  }
  return null;
}
