from pathlib import Path

BASE = Path(__file__).resolve().parent
tpl = (BASE / 'proj' / 'UIShellR4Audit.dproj').read_text(encoding='utf-8-sig')
BS = chr(92)
SRC_OLD = BS.join(['..'] * 5 + ['Tests', 'Probes', 'HB-UIShellProbe', 'UIShell.R4Audit.dpr'])
SEARCH_OLD = ';'.join([BS.join(['..'] * 5 + ['Core']), BS.join(['..'] * 5 + ['VCL']),
                       BS.join(['..'] * 5 + ['Persistence']),
                       BS.join(['..'] * 5 + ['Tools', 'UIShellGallery']),
                       BS.join(['..'] * 5 + ['Tests', 'Probes', 'HB-UIShellProbe'])]) + ';$(DCC_UnitSearchPath)'
SEARCH_NEW = ';'.join([BS.join(['..'] * 5 + ['Core']), BS.join(['..'] * 5 + ['VCL']),
                       BS.join(['..'] * 5 + ['Persistence']),
                       BS.join(['..'] * 5 + ['Tools', 'UIShellGallery']),
                       BS.join(['..'] * 5 + ['Tools', 'Gallery']),
                       BS.join(['..'] * 5 + ['Tests', 'Probes', 'HB-UIShellProbe'])]) + ';$(DCC_UnitSearchPath)'

projects = [
    ('UIShellR3Audit', 'UIShellR3Audit', ['Tests', 'Probes', 'HB-UIShellProbe', 'UIShell.R3Audit.dpr'], 'Console', 'A3'),
    ('UIShellP1Audit', 'UIShellP1Audit', ['Tests', 'Probes', 'HB-UIShellProbe', 'UIShell.P1Audit.dpr'], 'Console', 'A4'),
    ('UIShellR1BoundaryAudit', 'UIShellR1BoundaryAudit', ['Tests', 'Probes', 'HB-UIShellProbe', 'UIShell.R1BoundaryAudit.dpr'], 'Console', 'A5'),
    ('HBUIShellGallery', 'HBUIShellGallery', ['Tools', 'UIShellGallery', 'HB.UIShellGallery.dpr'], 'GUI', 'A6'),
    ('HBThemeGallery', 'HBThemeGallery', ['Tools', 'Gallery', 'hbtheme_gallery.dpr'], 'GUI', 'A7'),
]

for name, pname, srcparts, apptype, gs in projects:
    src = BS.join(['..'] * 5 + srcparts)
    t = tpl
    t = t.replace('{5A12C001-0000-4000-8000-0000000000A1}', '{5A12C001-0000-4000-8000-0000000000' + gs + '}')
    t = t.replace(SRC_OLD, src)
    t = t.replace('>UIShellR4Audit<', '>' + pname + '<')
    t = t.replace(BS.join(['..', 'out', 'dcu', 'UIShellR4Audit']), BS.join(['..', 'out', 'dcu', pname]))
    t = t.replace(SEARCH_OLD, SEARCH_NEW)
    if apptype == 'GUI':
        t = t.replace('        <AppType>Console</AppType>\n', '')
    t = t.replace('>AutoFixHarness.dpr<', '>' + srcparts[-1] + '<')
    t = t.replace('<Platform Condition="\'$(Platform)\'==\'\'">Win64</Platform>',
                  '<Platform Condition="\'$(Platform)\'==\'\'">Win32</Platform>')
    (BASE / 'proj' / (name + '.dproj')).write_text(t, encoding='utf-8-sig')
    print('wrote', name, apptype)
