# Profil + pastille (2026-12-20) : rééquilibrage du poids visuel des icônes « profil + signe »
#   silhouette d'unfollow décalée de 5 vers la droite (tête en 30 ; 20), signe en pastille r 10 en (46 ; 45),
#   détourée de l'écart 3 sur le corps, symbole blanc en trait 3,2 (bouclier : la forme sert de pastille).
#   Remplace les versions « signe à droite » d'inscription.py et de lot2.py.
# usage : python3 profils.py <dossier de sortie> [noms…]
import os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
L = {'__file__': os.path.join(ICI, 'lot2.py')}
exec(open(os.path.join(ICI, 'lot2.py')).read().split('\nif __name__')[0], L)
st, fill, disque, lisse, GAP = L['st'], L['fill'], L['disque'], L['lisse'], L['GAP']
groupe = L['A']['groupe']
HX = 30                                  # centre de la tête (25 dans l'ancienne version)
BX, BY, BR = 46, 45, 10                  # pastille

def perso(mode): return groupe(1, HX, 20, mode)
def pastille(motif, forme=None, zone=None):
    zone = zone or disque(BX, BY, BR + GAP, '#fff')
    forme = forme or disque(BX, BY, BR)
    return perso('contour') + zone + forme + motif, perso('plein') + zone + forme + motif
blanc = lambda d, w=3.2: st(d, w, '#fff')

def inscription(): return pastille(blanc('M46 40V50M41 45H51'))
def unfollow(): return pastille(blanc('M41 45H51'))
def profil_valide(): return pastille(blanc('M41.4 45.4L44.6 48.6L50.6 42.4'))
def profil_retire(): return pastille(blanc('M42.5 41.5L49.5 48.5M49.5 41.5L42.5 48.5'))
def profil_question():
    return pastille(blanc('M42.9 41.2A3.2 3.2 0 1 1 47.6 43.9C46.6 44.5 46 45.2 46 46.5', 3) + disque(46, 50.2, 1.8, '#fff'))
def profil_horloge(): return pastille(blanc('M46 39.5V45.5L49.5 47.5'))
BOUCLIER = 'M46 35.5L54.5 38.5V44.5C54.5 49.5 51 52.8 46 54.5C41 52.8 37.5 49.5 37.5 44.5V38.5Z'
def profil_bouclier():
    return pastille(blanc('M42.3 44.8L45 47.5L49.8 42.3', 2.8), forme=fill(BOUCLIER, '#000', 1.5),
                    zone=fill(BOUCLIER, '#fff', 1.5 + 2*GAP))

PISTES = {'inscription': inscription, 'unfollow': unfollow, 'profil-valide': profil_valide,
          'profil-retire': profil_retire, 'profil-question': profil_question, 'profil-horloge': profil_horloge,
          'profil-bouclier': profil_bouclier}

def construire(nm):   # pas de recentrage : la place est choisie pour l'équilibre optique
    c, p = PISTES[nm]()
    return lisse.lisse(c, rc=0.6), lisse.lisse(p, rc=0.6, ro=0.0), None

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in (sys.argv[2:] or list(PISTES)):
        c, p, _ = construire(nm)
        for suf, b in (('', c), ('-plein', p)):
            open(os.path.join(out, nm + suf + '.svg'), 'w').write(lisse.H + b + '</svg>')
        print(nm, end=' ', flush=True)
    print()
