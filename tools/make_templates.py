"""生成最小、合法的空白 Office 文件。用法：python3 make_templates.py 输出目录"""
import sys, zipfile, pathlib
out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
H = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
PR = 'http://schemas.openxmlformats.org/package/2006/relationships'
CT = 'http://schemas.openxmlformats.org/package/2006/content-types'
A = 'http://schemas.openxmlformats.org/drawingml/2006/main'
P = 'http://schemas.openxmlformats.org/presentationml/2006/main'
W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'
S = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
def rels(*x): return H + f'<Relationships xmlns="{PR}">' + ''.join(f'<Relationship Id="rId{i+1}" Type="{R}/{t}" Target="{g}"/>' for i, (t, g) in enumerate(x)) + '</Relationships>'
def types(*x): return H + f'<Types xmlns="{CT}"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>' + ''.join(f'<Override PartName="{p}" ContentType="application/vnd.openxmlformats-officedocument.{c}+xml"/>' for p, c in x) + '</Types>'
def write(name, parts):
    with zipfile.ZipFile(out / name, 'w', zipfile.ZIP_DEFLATED) as z:
        for k, v in parts.items(): z.writestr(k, v)
def clr(n, v): return f'<a:{n}><a:srgbClr val="{v}"/></a:{n}>'
FONT = '<a:latin typeface="{l}"/><a:ea typeface=""/><a:cs typeface=""/><a:font script="Hans" typeface="{h}"/>'
FILL = '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
theme = H + f'<a:theme xmlns:a="{A}" name="Office"><a:themeElements><a:clrScheme name="Office"><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1>' + ''.join(clr(*c) for c in [('dk2', '44546A'), ('lt2', 'E7E6E6'), ('accent1', '4472C4'), ('accent2', 'ED7D31'), ('accent3', 'A5A5A5'), ('accent4', 'FFC000'), ('accent5', '5B9BD5'), ('accent6', '70AD47'), ('hlink', '0563C1'), ('folHlink', '954F72')]) + '</a:clrScheme><a:fontScheme name="Office"><a:majorFont>' + FONT.format(l='Calibri Light', h='等线 Light') + '</a:majorFont><a:minorFont>' + FONT.format(l='Calibri', h='等线') + '</a:minorFont></a:fontScheme><a:fmtScheme name="Office"><a:fillStyleLst>' + FILL * 3 + '</a:fillStyleLst><a:lnStyleLst>' + ''.join(f'<a:ln w="{w}">{FILL}</a:ln>' for w in (6350, 12700, 19050)) + '</a:lnStyleLst><a:effectStyleLst>' + '<a:effectStyle><a:effectLst/></a:effectStyle>' * 3 + '</a:effectStyleLst><a:bgFillStyleLst>' + FILL * 3 + '</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>'

# Word：A4，正文 11 磅
write('Word 文档.docx', {
    '[Content_Types].xml': types(('/word/document.xml', 'wordprocessingml.document.main'), ('/word/styles.xml', 'wordprocessingml.styles'), ('/word/theme/theme1.xml', 'theme')),
    '_rels/.rels': rels(('officeDocument', 'word/document.xml')),
    'word/_rels/document.xml.rels': rels(('styles', 'styles.xml'), ('theme', 'theme/theme1.xml')),
    'word/theme/theme1.xml': theme,
    'word/styles.xml': H + f'<w:styles xmlns:w="{W}"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:asciiTheme="minorHAnsi" w:eastAsiaTheme="minorEastAsia" w:hAnsiTheme="minorHAnsi" w:cstheme="minorBidi"/><w:sz w:val="22"/><w:szCs w:val="22"/><w:lang w:val="en-US" w:eastAsia="zh-CN" w:bidi="ar-SA"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style></w:styles>',
    'word/document.xml': H + f'<w:document xmlns:w="{W}"><w:body><w:p/><w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr></w:body></w:document>',
})
# Excel
write('Excel 表格.xlsx', {
    '[Content_Types].xml': types(('/xl/workbook.xml', 'spreadsheetml.sheet.main'), ('/xl/worksheets/sheet1.xml', 'spreadsheetml.worksheet'), ('/xl/styles.xml', 'spreadsheetml.styles'), ('/xl/theme/theme1.xml', 'theme')),
    '_rels/.rels': rels(('officeDocument', 'xl/workbook.xml')),
    'xl/_rels/workbook.xml.rels': rels(('worksheet', 'worksheets/sheet1.xml'), ('styles', 'styles.xml'), ('theme', 'theme/theme1.xml')),
    'xl/theme/theme1.xml': theme,
    'xl/workbook.xml': H + f'<workbook xmlns="{S}" xmlns:r="{R}"><sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/worksheets/sheet1.xml': H + f'<worksheet xmlns="{S}"><sheetData/></worksheet>',
    'xl/styles.xml': H + f'<styleSheet xmlns="{S}"><fonts count="1"><font><sz val="12"/><color theme="1"/><name val="Calibri"/><family val="2"/><scheme val="minor"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
})
# PowerPoint：16:9，一页标题页，带「标题页」「标题和内容」两种版式
NS = f'xmlns:a="{A}" xmlns:r="{R}" xmlns:p="{P}"'
GRP = '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
def sp(i, name, ph, box=None, text='', body='<a:bodyPr/>'):
    x = '<p:spPr>' + (f'<a:xfrm><a:off x="{box[0]}" y="{box[1]}"/><a:ext cx="{box[2]}" cy="{box[3]}"/></a:xfrm>' if box else '') + ('<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>' if box else '') + '</p:spPr>'
    run = f'<a:r><a:rPr lang="zh-CN"/><a:t>{text}</a:t></a:r>' if text else '<a:endParaRPr lang="zh-CN"/>'
    return f'<p:sp><p:nvSpPr><p:cNvPr id="{i}" name="{name}"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph {ph}/></p:nvPr></p:nvSpPr>{x}<p:txBody>{body}<a:lstStyle/><a:p>{run}</a:p></p:txBody></p:sp>'
def tree(*s): return f'<p:cSld{{name}}><p:spTree>{GRP}{"".join(s)}</p:spTree></p:cSld>'
MAP = '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>'
def lvl(n, sz, mar, ind, bullet, algn='l', font='+mn'):
    return f'<a:lvl{n}pPr marL="{mar}" indent="{ind}" algn="{algn}" defTabSz="914400" rtl="0" eaLnBrk="1" latinLnBrk="0" hangingPunct="1"><a:lnSpc><a:spcPct val="90000"/></a:lnSpc><a:spcBef><a:spcPts val="{1000 if bullet else 0}"/></a:spcBef>' + ('<a:buFont typeface="Arial"/><a:buChar char="•"/>' if bullet else '<a:buNone/>') + f'<a:defRPr sz="{sz}" kern="1200"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill><a:latin typeface="{font}-lt"/><a:ea typeface="{font}-ea"/><a:cs typeface="{font}-cs"/></a:defRPr></a:lvl{n}pPr>'
T, B = (838200, 365125, 10515600, 1325563), (838200, 1825625, 10515600, 4351338)
master = H + f'<p:sldMaster {NS}>' + tree(sp(2, '标题', 'type="title"', T, '单击编辑标题', '<a:bodyPr anchor="ctr"><a:normAutofit/></a:bodyPr>'), sp(3, '内容', 'type="body" idx="1"', B, '单击编辑文本', '<a:bodyPr><a:normAutofit/></a:bodyPr>')).replace('{name}', '').replace('<p:spTree>', '<p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg><p:spTree>') + '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/><p:sldLayoutId id="2147483650" r:id="rId2"/></p:sldLayoutIdLst><p:txStyles><p:titleStyle>' + lvl(1, 4400, 0, 0, False, font='+mj') + '</p:titleStyle><p:bodyStyle>' + ''.join(lvl(i + 1, s, 228600 + 457200 * i, -228600, True) for i, s in enumerate((2800, 2400, 2000, 1800, 1800))) + '</p:bodyStyle><p:otherStyle/></p:txStyles></p:sldMaster>'
C = '<a:bodyPr anchor="b"><a:normAutofit/></a:bodyPr>'
l1 = H + f'<p:sldLayout {NS} type="title" preserve="1">' + tree(sp(2, '标题', 'type="ctrTitle"', (1524000, 1122363, 9144000, 2387600), '单击编辑标题', C), sp(3, '副标题', 'type="subTitle" idx="1"', (1524000, 3602038, 9144000, 1655762), '单击编辑副标题')).replace('{name}', ' name="标题页"').replace('<a:lstStyle/>', '<a:lstStyle><a:lvl1pPr marL="0" indent="0" algn="ctr"><a:buNone/><a:defRPr sz="6000"/></a:lvl1pPr></a:lstStyle>', 1).replace('<a:lstStyle/>', '<a:lstStyle><a:lvl1pPr marL="0" indent="0" algn="ctr"><a:buNone/><a:defRPr sz="2400"/></a:lvl1pPr></a:lstStyle>', 1) + MAP + '</p:sldLayout>'
l2 = H + f'<p:sldLayout {NS} type="obj" preserve="1">' + tree(sp(2, '标题', 'type="title"', None, '单击编辑标题'), sp(3, '内容', 'idx="1"', None, '单击编辑文本')).replace('{name}', ' name="标题和内容"') + MAP + '</p:sldLayout>'
slide = H + f'<p:sld {NS}>' + tree(sp(2, '标题 1', 'type="ctrTitle"'), sp(3, '副标题 2', 'type="subTitle" idx="1"')).replace('{name}', '') + MAP + '</p:sld>'
pm = 'presentationml.'
write('PPT 演示文稿.pptx', {
    '[Content_Types].xml': types(('/ppt/presentation.xml', pm + 'presentation.main'), ('/ppt/slideMasters/slideMaster1.xml', pm + 'slideMaster'), ('/ppt/slideLayouts/slideLayout1.xml', pm + 'slideLayout'), ('/ppt/slideLayouts/slideLayout2.xml', pm + 'slideLayout'), ('/ppt/slides/slide1.xml', pm + 'slide'), ('/ppt/theme/theme1.xml', 'theme')),
    '_rels/.rels': rels(('officeDocument', 'ppt/presentation.xml')),
    'ppt/presentation.xml': H + f'<p:presentation {NS}><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>',
    'ppt/_rels/presentation.xml.rels': rels(('slideMaster', 'slideMasters/slideMaster1.xml'), ('slide', 'slides/slide1.xml'), ('theme', 'theme/theme1.xml')),
    'ppt/theme/theme1.xml': theme, 'ppt/slideMasters/slideMaster1.xml': master,
    'ppt/slideMasters/_rels/slideMaster1.xml.rels': rels(('slideLayout', '../slideLayouts/slideLayout1.xml'), ('slideLayout', '../slideLayouts/slideLayout2.xml'), ('theme', '../theme/theme1.xml')),
    'ppt/slideLayouts/slideLayout1.xml': l1, 'ppt/slideLayouts/slideLayout2.xml': l2,
    'ppt/slideLayouts/_rels/slideLayout1.xml.rels': rels(('slideMaster', '../slideMasters/slideMaster1.xml')),
    'ppt/slideLayouts/_rels/slideLayout2.xml.rels': rels(('slideMaster', '../slideMasters/slideMaster1.xml')),
    'ppt/slides/slide1.xml': slide, 'ppt/slides/_rels/slide1.xml.rels': rels(('slideLayout', '../slideLayouts/slideLayout1.xml')),
})
(out / 'Markdown.md').write_text(''); (out / '纯文本.txt').write_text('')
