# 把原型源文件改成能接八种语言。每一处改动都要正好命中一次，不然就停下
use strict; use warnings; use utf8; my ($dir) = @ARGV; binmode STDOUT, ':utf8'; my $n = 0;
sub edit { my ($f,@e) = @_; open my $h,'<:raw',"$dir/$f" or die "$f: $!"; local $/; my $t = <$h>; close $h; utf8::decode($t);
  while (my ($a,$b,$m) = splice @e,0,3) { my $c = () = $t =~ /\Q$a\E/g; die "$f: found $c times, expected $m: $a\n" if $c != $m; $t =~ s/\Q$a\E/$b/g; $n++ }
  utf8::encode($t); open $h,'>:raw',"$dir/$f" or die $!; print $h $t; close $h }
edit('line.js',
  "el.classList.toggle('la', !S.T[lang].cjk); return true;", "el.classList.toggle('la', !S.T[lang].cjk); el.querySelectorAll('.c-pct small').forEach((x) => { x.textContent = S.X[lang].unit; }); return true;", 1,
  "const cjk = S.T[m.lang].cjk, bits = cjk ? [...m.word] : [m.word], kind = cjk ? 'cjk' : 'latin';", "const cjk = S.X[m.lang].band === 'stack', bits = cjk ? [...m.word] : [m.word], kind = cjk ? 'cjk' : 'latin', shape = bits.map((x) => (x === ' ' ? '_' : '#')).join('');", 1,
  "if (!box.classList.contains(kind) || box.children.length !== bits.length) {", "if (!box.classList.contains(kind) || box.dataset.s !== shape) {", 1,
  "n = H(`<div class=\"c-four \${kind}\" aria-hidden=\"true\">\${bits.map(() => '<span></span>').join('')}</div>`);", "n = H(`<div class=\"c-four \${kind}\" data-s=\"\${shape}\" aria-hidden=\"true\">\${bits.map((x) => (x === ' ' ? '<span class=\"sp\"></span>' : '<span></span>')).join('')}</div>`);", 1,
  "\$('.num').innerHTML = `\${S.level[src]}<small>%</small>`;", "\$('.num').innerHTML = `\${S.level[src]}<small>\${S.unitOf(el)}</small>`;", 2,
  "\$('.c-lap .num').innerHTML = `\${S.level.lap}<small>%</small>`;", "\$('.c-lap .num').innerHTML = `\${S.level.lap}<small>\${S.unitOf(el)}</small>`;", 1,
  "n.known ? `\${S.level.lap}<small>%</small>` : '—';", "n.known ? `\${S.level.lap}<small>\${S.unitOf(el)}</small>` : '—';", 1,
  "comma = S.T[m.lang].cjk ? '，' : ', ';", "comma = S.X[m.lang].comma;", 1,
  "el.setAttribute('aria-valuetext', none || v + '%');", "el.setAttribute('aria-valuetext', none || v + S.unitOf(el));", 1,
  "\$('.num').innerHTML = `\${m.value}<small>%</small>`;", "\$('.num').innerHTML = `\${m.value}<small>\${S.unitOf(el)}</small>`;", 1,
  "speak(el, m.lang); banner(ban, m); text(\$('.vh'), m.say);", "if (speak(el, m.lang) && was && was.bright.on) \$('.num').innerHTML = `\${S.level[src]}<small>\${S.unitOf(el)}</small>`; banner(ban, m); text(\$('.vh'), m.say);", 1,
  "class=\"\${x.first ? 'first' : ''} \${x.open ? 'on' : ''}\"", "\${x.l ? `data-l=\"\${x.l}\"` : ''} class=\"\${x.first ? 'first' : ''} \${x.open ? 'on' : ''}\"", 1);
edit('core.js', "el.dataset.none || v + '%')", "el.dataset.none || v + S.unitOf(el))", 1);
edit('film.js', "t.filter(Boolean).join(S.T[S.lang].cjk ? '' : ' ');", "t.filter(Boolean).join(S.X[S.lang].join);", 1,
  "? (S.T[S.lang].cjk ? '' : ' ') : S.L().stop);", "? S.X[S.lang].join : S.L().stop);", 1,
  "(d && !S.T[S.lang].cjk ? ' ' : '')", "(d ? S.X[S.lang].join : '')", 1);
edit('desk.js', "`\${L.word.run} \${Math.round(m.pct)}%`", "`\${L.word.run} \${Math.round(m.pct)}\${S.X[a.lang].unit}`", 1,
  "const tag = a.lang + a.ext + a.note + a.start + a.uac;", "dt.dataset.l = a.lang; dt.lang = S.T[a.lang].tag; const tag = a.lang + a.ext + a.note + a.start + a.uac;", 1);
edit('app.js', "...Object.keys(S.T).map((l) => ({ label: S.T[l].name, do: 'lang:' + l, lang: S.T[l].tag, pick: l === a.lang })),", "{ label: S.FOLLOW[a.lang], do: 'lang:auto', pick: !!a.follow }, ...S.menuOrder.map((l) => ({ label: S.T[l].name, do: 'lang:' + l, lang: S.T[l].tag, l, pick: !a.follow && l === a.lang })),", 1,
  "if (d.startsWith('lang:')) return { ...a, lang: d.slice(5) };", "if (d === 'lang:auto') return { ...a, lang: S.windows, follow: true }; if (d.startsWith('lang:')) return { ...a, lang: d.slice(5), follow: false };", 1);
print "$n edits\n";
