/* A first idea of the 16:9 card for each direction, drawn on a canvas of 1600 x 900. The website has one picture for both languages. */
const COVERS = {
  a(x) {
    const PAPER = '#f8f7f5', INK = '#001122', M = 72, R = 1528, TH = 44, y = 146, H = 346, SLIP = 410, sy = 716, hx = M + (R - M) * .62;
    const rect = (c, a, b, w, h) => { x.fillStyle = c; x.fillRect(a, b, w, h); };
    rect(PAPER, 0, 0, 1600, 900); rect(INK, M, 0, TH, sy + TH); rect(INK, 0, y, 1600, H); rect('#f4a000', SLIP, y, 1600, H);
    rect(INK, SLIP + M, y, TH, H); rect(INK, SLIP + M, y + H / 2 - TH / 2, 150, TH);
    x.font = '383px "P Garamond"'; x.letterSpacing = '-4.6px'; x.fillText('HDR', SLIP + 256, y + H / 2 + 383 * .325);
    rect(INK, hx, sy + TH / 2 - 2, R - hx, 4); rect(INK, M, sy, hx - 88 - M, TH); rect(PAPER, hx - 88, sy - 50, 176, 144); rect(INK, hx - 66, sy + TH / 2 - 66, 132, 132);
    x.letterSpacing = '-4px'; x.textAlign = 'right'; x.font = '95px "P Garamond"'; x.fillText('%', R, sy - 40); const w = x.measureText('%').width; x.font = '190px "P Garamond"'; x.fillText('62', R - w - 2, sy - 40);
    x.textAlign = 'left'; x.letterSpacing = '0px';
  },
  b(x) {
    const cols = 200, rows = 113, c = document.createElement('canvas');
    const five = cover(cols, rows, (g) => { g.font = '146px "P Garamond"'; g.fillText('5', 14, 104); g.font = '146px "P Garamond"'; g.fillText('%', 80, 104); });
    paintCells(c, cols, rows, (q, y) => lit(q, y, 1 + Math.floor(q / 10)) === !!five[y * cols + q]);
    x.imageSmoothingEnabled = false; x.drawImage(c, 0, 0, 1600, 904); x.imageSmoothingEnabled = true;
  },
  c(x) {
    x.fillStyle = '#001122'; x.fillRect(0, 0, 1600, 900);
    const S = 344, base = 578, cells = [20, 10, 5], light = [.3, .5, .76], fit = [[4, 6], [3, 4], [2, 3]];
    x.imageSmoothingEnabled = false;
    ['黑', '一', '会'].forEach((w, i) => { const k = cells[i], c = document.createElement('canvas'), W = Math.ceil(380 / k) * k, H = Math.ceil(420 / k) * k;
      lowRes(c, W, H, k, light[i], (g) => { g.font = `900 ${S}px "Noto Serif SC"`; g.fillText(w, 5 + fit[i][0], 320 + fit[i][1]); });
      x.drawImage(c, 58 + i * S - fit[i][0], base - 320 - fit[i][1], W, H); });
    x.imageSmoothingEnabled = true; x.fillStyle = '#f8f7f5'; x.font = `900 ${S}px "Noto Serif SC"`; x.fillText('儿', 63 + 3 * S, base); x.fillStyle = '#1ed860'; x.fillRect(1472, base - 34, 56, 56);
  },
};
