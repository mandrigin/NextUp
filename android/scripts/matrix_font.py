"""Generate NextUp's dot-matrix clock with fontTools (only needed to edit glyphs)."""
from pathlib import Path
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString

# Each number is one row of six dots, most significant bit on the left.
shapes = [
    [30,51,51,51,51,51,51,51,30], [12,28,60,12,12,12,12,12,63],
    [30,51,3,3,6,12,24,48,63], [62,3,3,3,30,3,3,3,62],
    [6,14,30,54,54,63,6,6,6], [63,48,48,62,3,3,3,51,30],
    [14,24,48,48,62,51,51,51,30], [63,3,3,6,12,12,24,24,24],
    [30,51,51,51,30,51,51,51,30], [30,51,51,51,31,3,3,6,28],
]
big = ['n'+str(i) for i in range(10)]
small = [n+'.seconds' for n in big]
glyphs, metrics = {}, {}

def glyph(name, rows, columns, scale=1):
    pen = TTGlyphPen(None)
    for y, row in enumerate(rows):
        for x in range(columns):
            if not row & (1 << (columns-1-x)):
                continue
            cx,cy,r = round((100*x+50)*scale),round((850-y*100)*scale),round(42*scale)
            pen.moveTo((cx+r,cy))
            pen.qCurveTo((cx+r,cy-r),(cx,cy-r))
            pen.qCurveTo((cx-r,cy-r),(cx-r,cy))
            pen.qCurveTo((cx-r,cy+r),(cx,cy+r))
            pen.qCurveTo((cx+r,cy+r),(cx+r,cy))
            pen.closePath()
    glyphs[name] = pen.glyph()
    metrics[name] = (round(100*(columns+1)*scale), round(8*scale))

glyph('.notdef', [], 4)
for i, shape in enumerate(shapes):
    glyph(big[i],shape,6)
    glyph(small[i],shape,6,.49)
glyph('colon',[0,0,1,0,0,0,1,0,0],1)
glyph('colon.seconds',[0,0,1,0,0,0,1,0,0],1,.49)
glyph('minus',[0,0,0,0,15,0,0,0,0],4)
font = FontBuilder(1000,isTTF=True)
font.setupGlyphOrder(list(glyphs))
font.setupCharacterMap({**{ord(str(i)):big[i] for i in range(10)},58:'colon',45:'minus',0x2212:'minus'})
font.setupGlyf(glyphs)
font.setupHorizontalMetrics(metrics)
font.setupHorizontalHeader(ascent=925,descent=-25)
font.setupNameTable({'familyName':'NextUp Matrix','styleName':'Regular','psName':'NextUpMatrix-Regular',
                     'fullName':'NextUp Matrix Regular','version':'Version 1.0'})
font.setupOS2(sTypoAscender=925,sTypoDescender=-25,sTypoLineGap=0,usWinAscent=925,usWinDescent=25)
font.setupPost()
# The launcher updates a real Chronometer. Shrink the final :ss pair, keeping h:mm large.
addOpenTypeFeaturesFromString(font.font, """
@big = [%s];
@small = [%s];
lookup shrink { sub @big by @small; sub colon by colon.seconds; } shrink;
feature calt {
    ignore sub colon' @big' @big' colon;
    sub colon' lookup shrink @big' lookup shrink @big' lookup shrink;
} calt;
""" % (' '.join(big),' '.join(small)))
font.font.recalcTimestamp=False
font.font['head'].created=font.font['head'].modified=3850000000
font.save(Path(__file__).resolve().parents[1]/'app/src/main/res/font/matrix.ttf')
