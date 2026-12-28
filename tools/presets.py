#!/usr/bin/env python3
"""Writes StudioLab/Resources/presets.json. Every plugin, parameter and range is checked against the real processors."""
import json, subprocess, sys, os
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
cat = {p['id']: p for p in json.loads(subprocess.check_output([os.environ.get('TMPDIR', '/tmp') + '/slt/run', 'catalog']))}
P = []
def add(name, group, info, chain, src='Vocal', tags=''): P.append(dict(name=name, group=group, info=info, source=src, tags=tags.split(), chain=[dict(plugin=c[0], params=c[1]) for c in chain]))
hp = lambda f=95: ('flt.hp', dict(freq=f, slope=1))
tune = lambda sp, hum=0, form=0, amt=100, **k: ('vox.autopitch', dict(speed=sp, human=hum, form=form, amt=amt, **k))
eq = lambda *b, **k: ('eq.par', {**{x: v for i, f, g, q in b for x, v in ((f'f{i}', f), (f'g{i}', g), (f'q{i}', q))}, **k})
comp = lambda t, r, a, rl, g=0, **k: ('comp.clean', dict(thr=t, ratio=r, att=a, rel=rl, gain=g, **k))
fet = lambda i, r, out, mix=100, a=120, rl=180: ('comp.fet', {'in': i, 'ratio': r, 'att': a, 'rel': rl, 'out': out, 'mix': mix})
ds = lambda t=-32, r=8, f=6800: ('vox.deess', dict(freq=f, thr=t, red=r))
plate = lambda d, m, pre=22, lo=260, hi=9500: ('rev.plate', dict(decay=d, mix=m, pre=pre, lo=lo, hi=hi))
dly = lambda s, fb, m, f=4200, duck=45: ('dly.ping', dict(sync=s, fb=fb, mix=m, filt=f, duck=duck))
V = 'Vocal'
add('Clean Rap', V, 'Forward, clear lead with steady level and controlled sibilance.', [hp(), eq((2, 280, -3, 1.1), (4, 3200, 2, .9), (6, 11000, 2, .7)), comp(-24, 3.5, 5, 90, 5), ds(-34, 7), plate(.8, 7)], tags='rap clean lead')
add('Underground Trap', V, 'Hard-tuned, dense and slightly gritty, with dark echoes behind it.', [hp(120), tune(4, trans=10), fet(16, 1, -8), eq((2, 320, -4, 1), (4, 2800, 3, .8), (6, 10000, 3, .7)), ds(-33, 9), ('sat.tube', dict(drive=7, bias=45, mix=45)), dly(4, 28, 14, 2800), plate(1.5, 14, hi=7000)], tags='trap tuned dark')
add('Aggressive Trap', V, 'In-your-face midrange with fast compression and a short room.', [hp(130), tune(6), fet(22, 3, -13, 85, 60, 90), eq((3, 1100, 2.5, .8), (4, 3600, 4, .9)), ('dst.over', dict(drive=12, tone=62, mix=22)), ds(-31, 10), ('rev.room', dict(size=25, decay=.4, mix=10))], tags='trap loud')
add('Melodic Rap', V, 'Smooth tuned lead sitting in a wide, soft space.', [hp(), tune(18, 25, vib=35), comp(-26, 3, 8, 130, 5), eq((2, 260, -3, 1), (5, 6500, 2, .8), (6, 12000, 3, .7)), ds(-34, 7), ('vox.double', dict(lvl=-13, det=8)), dly(4, 30, 13), plate(2.2, 18)], tags='melodic tuned')
add('Hyperpop', V, 'Tiny, glassy and perfectly tuned, with sparkle and width.', [hp(170), tune(0, form=3, trans=0), fet(20, 2, -12), eq((2, 400, -3, 1), (5, 7000, 3, .8), (6, 13000, 5, .7)), ds(-33, 10, 7600), ('vox.excite', dict(amt=45, type=2)), ('mod.chorus', dict(mix=22, rate=.9)), ('rev.shim', dict(mix=12, decay=2.6, fb=40))], tags='hyperpop tuned bright')
add('Rage', V, 'Distorted, wide and tuned for synth-heavy beats.', [hp(140), tune(2, trans=0), fet(24, 4, -15, 80), ('dst.multi', dict(alg=0, drive=16, curve=70, pre=250, post=7000, mix=30)), eq((3, 900, -2, 1), (4, 3000, 4, .8), (6, 10000, 2, .7)), ds(-30, 10), ('vox.double', dict(lvl=-10, det=14, pan=100)), dly(4, 38, 18, 3500), plate(1.8, 16)], tags='rage loud tuned')
add('Dark Vocals', V, 'Low, smooth and moody, with the top rolled away.', [hp(75), tune(14, 10, -2), ('comp.opto', dict(sens=55, out=4)), eq((1, 140, 2, .7), (5, 7000, -3, .7), lp=9500), ('sat.tape', dict(sat=45, speed=0)), ds(-34, 7), ('dly.tape', dict(sync=3, fb=35, mix=14, filt=2200)), ('rev.hall', dict(decay=3.4, mix=16, damp=3000))], tags='dark')
add('Airy Vocals', V, 'Breathy, light and floating.', [hp(160), tune(30, 30, vib=40), comp(-28, 2.5, 12, 160, 5), eq((2, 300, -4, .9), (6, 12500, 6, .6)), ds(-36, 8, 7800), ('vox.excite', dict(amt=30, type=2, freq=6000)), ('rev.hall', dict(decay=3.8, mix=24, pre=40))], tags='airy soft')
add('Bright Vocals', V, 'Polished presence without harshness.', [hp(110), comp(-25, 3.5, 6, 100, 5), eq((2, 300, -3, 1), (4, 3500, 2.5, .8), (6, 11500, 4, .7)), ('vox.dyness', dict(max=9)), plate(1.2, 10)], tags='bright clean')
add('Deep Vocals', V, 'Bigger voice with a low layer underneath.', [hp(60), ('vox.formant', dict(form=-3)), ('vox.oct', dict(dir=0, mix=26)), comp(-24, 3, 10, 140, 4), eq((1, 120, 2.5, .7), (2, 350, -2, 1)), ds(-34, 6), plate(1.4, 9)], tags='deep pitch')
add('Phone Vocals', V, 'Narrow band call with a touch of dirt.', [('flt.phone', dict(lo=420, hi=3200, sat=40, noise=12)), comp(-26, 5, 3, 80, 4), ('rev.room', dict(size=12, decay=.25, mix=6))], tags='phone fx')
add('Distorted Vocals', V, 'Blown-out and aggressive, still readable.', [hp(180), fet(22, 3, -12), ('dst.multi', dict(alg=3, drive=26, curve=60, pre=300, post=5500, mix=65)), eq((4, 2600, 3, .8), (5, 6500, -3, .9)), ('dyn.gate', dict(thr=-38, rel=120)), ('rev.room', dict(size=30, decay=.5, mix=9))], tags='distorted loud')
add('Lo-Fi Vocals', V, 'Old tape, narrow top and gentle wobble.', [hp(140), comp(-26, 3, 12, 150, 4), ('lo.wow', dict(wd=22, fd=14)), ('sat.tape', dict(sat=60, speed=0)), ('flt.lp', dict(freq=6200, slope=0)), ('lo.vinyl', dict(noise=18, crk=22, pop=6)), ('rev.room', dict(size=35, decay=.6, mix=12))], tags='lofi')
add('Adlibs', V, 'Filtered, wide and pushed back behind the lead.', [hp(320), tune(3), fet(18, 2, -12), ('flt.lp', dict(freq=7500, slope=0)), ('vox.double', dict(lvl=-6, pan=100, det=12)), dly(5, 45, 26, 3200, 0), plate(2.4, 26), ('ste.wide', dict(width=150))], tags='adlib wide')
add('Doubles', V, 'Tight and tucked, made for a second recording under the lead.', [hp(180), tune(5), comp(-30, 5, 2, 70, 5), eq((4, 3000, -2, .8), (6, 10000, 2, .7)), ds(-38, 12), ('ste.wide', dict(width=135))], tags='double')
add('Harmonies', V, 'Two extra voices in your key, softened and spread.', [hp(170), tune(6), ('vox.harm', dict(v1=1, v2=2, l1=-5, l2=-7, pan=90)), comp(-28, 3.5, 6, 120, 4), ds(-36, 9), plate(2.4, 22)], tags='harmony')
add('Spoken Word', V, 'Even, close and natural for podcasts and voice-over.', [hp(80), ('vox.plosive', {}), ('dyn.expand', dict(thr=-48, range=12)), ('vox.rider', dict(tgt=-20, range=6)), comp(-22, 3, 8, 140, 4), eq((2, 250, -2, 1), (4, 3500, 1.5, .8)), ds(-34, 6)], tags='podcast speech')
add('Singing', V, 'Natural correction, warm levelling and a rich plate.', [hp(85), tune(90, 45, vib=70), ('comp.opto', dict(sens=48, out=4)), comp(-20, 2.5, 4, 90, 2), eq((2, 280, -2, .9), (5, 5500, 1.5, .8), (6, 12000, 2.5, .7)), ds(-34, 6), ('rev.plate', dict(decay=2.3, pre=34, mix=17))], tags='singing natural')
D, B, S, M = 'Drums', 'Bass', 'Instruments', 'Master'
add('Punchy Drum Bus', D, 'More snap and glue for a full kit.', [('dyn.trans', dict(att=30, sus=-8)), ('comp.vca', dict(thr=-16, ratio=4, att=20, rel=90, gain=3)), ('sat.console', dict(drive=8)), ('dyn.clip', dict(drive=3))], D)
add('Crushed Drums', D, 'Parallel smash for rage and trap drums.', [('comp.fet', {'in': 28, 'ratio': 4, 'out': -14, 'mix': 45}), ('dst.multi', dict(alg=0, drive=14, curve=50, mix=35)), ('dyn.clip', dict(drive=5))], D)
add('Lo-Fi Drums', D, 'Dusty sampler tone.', [('lo.crush', dict(bits=11)), ('lo.down', dict(rate=22000, filt=1)), ('sat.tape', dict(sat=55, speed=0)), ('flt.lp', dict(freq=9500, slope=0))], D)
add('808 Hard', B, 'Loud, distorted 808 that reads on phone speakers.', [('sat.trans', dict(drive=16, low=60)), ('dst.over', dict(drive=16, tone=40, mix=35)), ('ste.monob', dict(freq=160)), ('dyn.clip', dict(drive=5))], B)
add('808 Clean', B, 'Tight low end with gentle harmonics.', [('eq.par', dict(f2=240, g2=-3)), ('sat.tube', dict(drive=6, mix=50)), ('comp.clean', dict(thr=-18, ratio=3, att=20, rel=120)), ('ste.monob', dict(freq=120))], B)
add('Wide Synth', S, 'Pushes synths out to make room for a vocal.', [('flt.hp', dict(freq=140)), ('mod.ensemble', dict(mix=40)), ('eq.dyn', dict(f2=2600, r2=-4, t2=-32)), ('ste.image', dict(w2=130, w3=165))], S)
add('Dream Keys', S, 'Soft wobble and a long tail.', [('mod.trem', dict(sync=0, rate=3.2, depth=20, off=90)), ('lo.wow', dict(wd=18)), ('dly.stereo', dict(mix=18)), ('rev.hall', dict(decay=4, mix=28))], S)
add('Dynamic', M, 'Barely there. Keeps the mix open and lively.', [('eq.par', dict(hp=24, g6=.8)), ('comp.vca', dict(thr=-12, ratio=1.6, att=30, rel=200, knee=10)), ('dyn.tp', {'in': 2, 'ceil': -1})], M)
add('Clean', M, 'Transparent level with careful low-end control.', [('eq.par', dict(hp=26, f2=260, g2=-1, g6=1.2)), ('comp.multi', dict(t1=-18, t2=-16, t3=-20, r1=2, r2=1.6, r3=1.8, att=15)), ('ste.monob', dict(freq=110)), ('dyn.tp', {'in': 4, 'ceil': -1})], M)
add('Warm', M, 'Tape body and rounded peaks.', [('sat.tape', {'in': 2, 'sat': 35, 'speed': 1, 'low': 55}), ('eq.bax', dict(lg=1.5, hg=.8)), ('comp.opto', dict(sens=22, out=1)), ('dyn.tp', {'in': 4, 'ceil': -1})], M)
add('Bright', M, 'Open top and a forward vocal.', [('eq.par', dict(hp=26, f2=300, g2=-1.5, f5=5500, g5=1, g6=2.5)), ('eq.dyn', dict(f3=3400, r3=-3, t3=-28)), ('comp.vca', dict(thr=-14, ratio=2, att=25, rel=150)), ('dyn.tp', {'in': 5, 'ceil': -1})], M)
add('Punchy', M, 'Loud drums that keep their hit.', [('eq.par', dict(hp=28, f1=70, g1=1.2)), ('dyn.trans', dict(att=14)), ('comp.multi', dict(t1=-20, t2=-18, t3=-22, r1=2.5, r2=2, r3=2, att=25)), ('dyn.clip', dict(drive=3, knee=35)), ('dyn.tp', {'in': 5, 'ceil': -1})], M)
add('Streaming-safe', M, 'Aims near -14 LUFS with a -1 dBTP ceiling.', [('eq.par', dict(hp=25)), ('comp.vca', dict(thr=-14, ratio=2, att=30, rel=180)), ('utl.loud', dict(tgt=-14, win=0, lim=8)), ('dyn.tp', {'in': 0, 'ceil': -1})], M)
I = []
def syn(name, tag, **p): I.append(dict(name=name, tag=tag, params=p))
W = dict(sine=0, tri=1, saw=2, pulse=3, sup=4, fm=5, b808=6)
syn('Sub 808', '808', wave=6, att=1, dec=1400, sus=0, rel=180, cut=2200, fenv=0, mono=1, glide=60, penv=30, pdec=28, drive=22, tune=0)
syn('Rage 808', '808', wave=6, att=1, dec=1800, sus=20, rel=120, cut=5200, fenv=10, mono=1, glide=45, penv=36, pdec=22, drive=78)
syn('Glide Bass', 'Bass', wave=2, det=10, sub=60, att=2, dec=500, sus=60, rel=120, cut=700, fenv=30, res=18, mono=1, glide=80)
syn('Reese', 'Bass', wave=2, det=70, sub=30, att=6, dec=900, sus=85, rel=200, cut=900, fenv=8, mono=1, glide=40, cho=25)
syn('Lab Keys', 'Keys', wave=5, det=18, att=2, dec=1500, sus=25, rel=380, cut=9000, fdec=900, fenv=20, cho=30)
syn('Glass Piano', 'Keys', wave=5, det=45, att=1, dec=1800, sus=10, rel=500, cut=12000, fdec=600, fenv=20)
syn('Toy Bell', 'Pluck', wave=5, det=78, att=1, dec=900, sus=0, rel=700, cut=14000, fdec=300, fenv=10, tune=12)
syn('Plugg Pluck', 'Pluck', wave=3, det=35, att=1, dec=320, sus=0, rel=260, cut=1400, fdec=160, fenv=60, res=22, cho=40)
syn('Rage Lead', 'Lead', wave=4, det=70, att=2, dec=600, sus=80, rel=160, cut=9000, fenv=10, res=10, drive=28)
syn('Mono Lead', 'Lead', wave=2, det=20, att=3, dec=400, sus=75, rel=140, cut=4200, fenv=22, mono=1, glide=55, vib=18)
syn('Whistle', 'Lead', wave=0, att=20, dec=300, sus=90, rel=200, cut=12000, fenv=0, mono=1, glide=90, vib=40, noise=6)
syn('Super Pad', 'Pad', wave=4, det=55, att=600, dec=2000, sus=80, rel=1600, cut=2600, fdec=2500, fenv=14, cho=50)
syn('Dark Choir', 'Pad', wave=1, det=0, sub=25, att=900, dec=2000, sus=85, rel=2200, cut=1500, fenv=10, cho=80, vib=22, noise=8)
syn('Tape Strings', 'Pad', wave=2, det=45, att=250, dec=1500, sus=75, rel=900, cut=3200, fenv=8, cho=70, vib=10)
bad = 0
def chk(w, pl, ps):
    global bad
    d = cat.get(pl)
    if not d: print('no plugin', w, pl); bad += 1; return
    m = {x['id']: x for x in d['params']}
    for k, v in ps.items():
        if k not in m: print('no param', w, pl, k); bad += 1
        elif not m[k]['min'] - 1e-6 <= v <= m[k]['max'] + 1e-6: print('range', w, pl, k, v, m[k]['min'], m[k]['max']); bad += 1
for p in P:
    for c in p['chain']: chk(p['name'], c['plugin'], c['params'])
for i in I: chk(i['name'], 'ins.synth', i['params'])
json.dump(dict(chains=P, synths=I), open(R + '/StudioLab/Resources/presets.json', 'w'), indent=1)
print(len(P), 'chains,', len(I), 'instruments,', bad, 'problems'); sys.exit(bad > 0)
