"""Regenere les icones dont le generateur est conserve et les compare aux fichiers de icones-famille.
Usage : python3 regenerer.py            -> ecrit dans sources/sortie/ et compare
Les scripts s'executent depuis ce dossier (ils importent les librairies voisines)."""
import os,sys,glob
ICI=os.path.dirname(os.path.abspath(__file__)); FAM=os.path.dirname(ICI); OUT=os.path.join(ICI,'sortie')
os.chdir(ICI); sys.path.insert(0,ICI); os.makedirs(OUT,exist_ok=True)
def part(fichier,coupe): return open(fichier).read().split(coupe)[0]
def cloche():
    ns={}; exec(part('bell5.py','\nV={'),ns); return ns['make'](17.5,(0.55,-2.4),4.6,5.0,7.0,2.0)
ANGLE_CRAYON=48   # angle commun du crayon (édition et nouveau message)
def edition():  # P1 : [point][mine][trait]
    ns={}; exec(part('edite2.py','\nif __name__'),ns); return ns['build'](ns['VP']['p1'][0],ANGLE_CRAYON,point=True)
def nouveau_message():
    from newf import nouveau_message as nm; return nm(ANGLE_CRAYON)
def sticker():  # piste C lissée (2026-12-19) : silhouette de v8.py, pointes arrondies, bande uniforme, yeux ovales
    from emote import emote_sticker; return emote_sticker()
def punaise():
    ns={}; exec(part('pin5.py','\nV={'),ns)
    return ns['fe']([(-8.5,0),(8.5,0),(5.5,13),(12,22),(-12,22),(-5.5,13)],[3.2,3.2,2.2,3,3,2.2],15,0.07)
def vide():
    ns={}; exec(part('vide.py','\nif __name__'),ns); return ns['vide']()
def connexion():  # A : porte + flèche entrante, raccords arrondis par lisse.py
    ns={'__file__':os.path.join(ICI,'login.py')}; exec(part('login.py','\nif __name__'),ns); c,p=ns['porte'](); cc,pp,_=ns['fin'](c,p)
    return ns['lisse'].H+cc+'</svg>', ns['lisse'].H+pp+'</svg>'
def deconnexion():  # A : porte à gauche, la flèche sort à droite
    ns={'__file__':os.path.join(ICI,'deconnexion.py')}; exec(part('deconnexion.py','\nif __name__'),ns)
    c,p=ns['piste_a'](); cc,pp,_=ns['L']['fin'](c,p); H=ns['lisse'].H
    return H+cc+'</svg>', H+pp+'</svg>'
def inscription():  # ancienne version (signe à droite), remplacée par profils.py le 2026-12-20 ; plus appelée
    ns={'__file__':os.path.join(ICI,'inscription.py')}; exec(part('inscription.py','\nif __name__'),ns)
    c,p=ns['piste_a'](); ns['L']['RO']=2.3; cc,pp,_=ns['L']['fin'](c,p,recentrer=False); H=ns['lisse'].H
    return H+cc+'</svg>', H+pp+'</svg>'
def amis():  # depuis le 2026-12-20 : même dessin que personnes (lot2.py) ; l'ancienne piste A reste dans amis.py
    return lot2('personnes')
def coeur():  # K2 : lobes larges, encoche vive, flancs courbés ; contour tracé le long d'une ligne médiane
    ns={'__file__':os.path.join(ICI,'coeur.py')}; exec(part('coeur.py','\nif __name__'),ns)
    c,p=ns['construire']('coeur-k2'); H=ns['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
def channel():  # mégaphone C2 : incliné de 18°, lissé, léger fish-eye (bombé 0,05)
    ns={'__file__':os.path.join(ICI,'megaphone.py')}; exec(part('megaphone.py','\nif __name__'),ns)
    import warnings
    with warnings.catch_warnings():
        warnings.simplefilter('ignore'); c,p=ns['PISTES']['megaphone-c2']()
    H=ns['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
_REG={}
def reglages(nm):  # page Réglages : une icône par section (reglages.py, PISTES)
    if not _REG:
        _REG.update({'__file__':os.path.join(ICI,'reglages.py')}); exec(part('reglages.py','\nif __name__'),_REG)
    c,p,_=_REG['construire'](nm); H=_REG['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
REGLAGES=['compte','securite-connexion','famille','portefeuille','publicites-donnees','securite-interactions','ce-que-vous-voyez',
          'activite','lecture-son','affichage','commentaires-medias','langue','stockage','batterie','aide','mentions-legales']
_L1={}
def lot1(nm):  # lot 1 de la correspondance SF : alertes et statuts (lot1.py, PISTES)
    if not _L1:
        _L1.update({'__file__':os.path.join(ICI,'lot1.py')}); exec(part('lot1.py','\nif __name__'),_L1)
    c,p,_=_L1['construire'](nm); H=_L1['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT1=['alerte','avertissement','erreur-synchro','coche','valide','certifie','info','question','fermer','croix-cercle',
      'ajouter-cercle','retirer-cercle','rond','rond-pointille','interdit','horloge','sablier','wifi','wifi-barre','wifi-alerte','options','masquer']
_L2={}
def lot2(nm):  # lot 2 de la correspondance SF : personnes et contacts (lot2.py, PISTES)
    if not _L2:
        _L2.update({'__file__':os.path.join(ICI,'lot2.py')}); exec(part('lot2.py','\nif __name__'),_L2)
    c,p,_=_L2['construire'](nm); H=_L2['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT2=['profil-cercle','personnes',   # profils à signe : voir PROFILS (profils.py)
      'main-levee','main-barree','pouce-bas','arobase','enveloppe','telephone','message-valide','sous-titres','repondre',
      'boite-reception','signaler']
_L3={}
def lot3(nm):  # lot 3 de la correspondance SF : médias et son (lot3.py, PISTES)
    if not _L3:
        _L3.update({'__file__':os.path.join(ICI,'lot3.py')}); exec(part('lot3.py','\nif __name__'),_L3)
    c,p,_=_L3['construire'](nm); H=_L3['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT3=['note','note-barree','haut-parleur','haut-parleur-faible','haut-parleur-muet','onde-audio','video-lecture',
      'camera-video','camera-video-barree','pellicule','pip','publications','carrousel','agrandir','reduire','page-cornee',
      'dossier','clavier']
_L4={}
def lot4(nm):  # lot 4 de la correspondance SF : caméra (lot4.py, PISTES)
    if not _L4:
        _L4.update({'__file__':os.path.join(ICI,'lot4.py')}); exec(part('lot4.py','\nif __name__'),_L4)
    c,p,_=_L4['construire'](nm); H=_L4['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT4=['filtres','eclair','eclair-barre','eclair-auto','retourner-camera','format','grille','grille-desactivee','grain',
      'minuteur-3','minuteur-10','effacer-gauche']
_L5={}
def lot5(nm):  # lot 5 de la correspondance SF : texte et listes (lot5.py, PISTES)
    if not _L5:
        _L5.update({'__file__':os.path.join(ICI,'lot5.py')}); exec(part('lot5.py','\nif __name__'),_L5)
    c,p,_=_L5['construire'](nm); H=_L5['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT5=['aligner-gauche','aligner-centre','aligner-droite','texte','abc','lettre','lettre-surlignee','taille-texte','citation',
      'texte-barre','liste','diese','retour-ligne','filtrer','curseurs','remplir-recherche']
_L6={}
def lot6(nm):  # lot 6 de la correspondance SF : éditeur, outils (lot6.py, PISTES)
    if not _L6:
        _L6.update({'__file__':os.path.join(ICI,'lot6.py')}); exec(part('lot6.py','\nif __name__'),_L6)
    c,p,_=_L6['construire'](nm); H=_L6['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT6=['ciseaux','recadrer','pivoter','annuler','actualiser','baguette','etincelles','miroir','calques','decouper',
      'compresser','vitesse','continuer','brouillon-programme','carre','selecteur']
_L7={}
def lot7(nm):  # lot 7 de la correspondance SF : éditeur, réglages image (lot7.py, PISTES)
    if not _L7:
        _L7.update({'__file__':os.path.join(ICI,'lot7.py')}); exec(part('lot7.py','\nif __name__'),_L7)
    c,p,_=_L7['construire'](nm); H=_L7['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT7=['lune','contraste','saturation','temperature','tourbillon','vagues']
_L8={}
def lot8(nm):  # lot 8 de la correspondance SF : carte et lieux (lot8.py, PISTES)
    if not _L8:
        _L8.update({'__file__':os.path.join(ICI,'lot8.py')}); exec(part('lot8.py','\nif __name__'),_L8)
    c,p,_=_L8['construire'](nm); H=_L8['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT8=['localisation','localisation-barree','repere','repere-barre','repere-cercle','repere-cercle-barre','repere-sol',
      'deplacer','trophee','boutique','avion','calendrier','mallette']
_L9={}
def lot9(nm):  # lot 9 de la correspondance SF : wallet, émotes et fêtes (lot9.py, PISTES)
    if not _L9:
        _L9.update({'__file__':os.path.join(ICI,'lot9.py')}); exec(part('lot9.py','\nif __name__'),_L9)
    c,p,_=_L9['construire'](nm); H=_L9['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT9=['coeur-cercle','flamme','cadeau','palette','appli-badge','lien-externe','couverts','feuille','ampoule','cotillon',
      'tasse','infini','main-salut','panier-retrait','copyright']
_L10={}
def lot10(nm):  # lot 10 de la correspondance SF : appareils et connexions (lot10.py, PISTES)
    if not _L10:
        _L10.update({'__file__':os.path.join(ICI,'lot10.py')}); exec(part('lot10.py','\nif __name__'),_L10)
    c,p,_=_L10['construire'](nm); H=_L10['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT10=['telephone-mobile','tablette','ordinateur','appareils','telephone-ondes','antenne','telephone-verrouille',
       'cle-scan','serveur','bouclier','applis-liees']
_L11={}
def lot11(nm):  # lot 11 de la correspondance SF : documents et données (lot11.py, PISTES)
    if not _L11:
        _L11.update({'__file__':os.path.join(ICI,'lot11.py')}); exec(part('lot11.py','\nif __name__'),_L11)
    c,p,_=_L11['construire'](nm); H=_L11['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT11=['document','document-recherche','archive','telecharger-document','telecharger','exporter','graphique',
       'sante-coeur','transparence','mouvement','bug']
_PF={}
def profils(nm):  # profil + pastille, rééquilibré (profils.py, PISTES)
    if not _PF:
        _PF.update({'__file__':os.path.join(ICI,'profils.py')}); exec(part('profils.py','\nif __name__'),_PF)
    c,p,_=_PF['construire'](nm); H=_PF['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
PROFILS=['inscription','unfollow','profil-valide','profil-retire','profil-question','profil-horloge','profil-bouclier']
_L12={}
def lot12(nm):  # lot 12 : compléments hors inventaire (lot12.py, PISTES)
    if not _L12:
        _L12.update({'__file__':os.path.join(ICI,'lot12.py')}); exec(part('lot12.py','\nif __name__'),_L12)
    c,p,_=_L12['construire'](nm); H=_L12['lisse'].H
    return H+c+'</svg>', H+p+'</svg>'
LOT12=['identification','commentaire-ouvrir','commentaire-lien','microphone']
ICONES={'channel':channel,'coeur':coeur,'amis':amis,'deconnexion':deconnexion,'connexion':connexion,'vide':vide,'punaise-c-fisheye':punaise,'cloche':cloche,'edition':edition,'nouveau-message-b-crayon':nouveau_message,'emote-sticker':sticker}
ICONES.update({nm:(lambda nm=nm: reglages(nm)) for nm in REGLAGES})
ICONES.update({nm:(lambda nm=nm: lot1(nm)) for nm in LOT1})
ICONES.update({nm:(lambda nm=nm: lot2(nm)) for nm in LOT2})
ICONES.update({nm:(lambda nm=nm: lot3(nm)) for nm in LOT3})
ICONES.update({nm:(lambda nm=nm: lot4(nm)) for nm in LOT4})
ICONES.update({nm:(lambda nm=nm: lot5(nm)) for nm in LOT5})
ICONES.update({nm:(lambda nm=nm: lot6(nm)) for nm in LOT6})
ICONES.update({nm:(lambda nm=nm: lot7(nm)) for nm in LOT7})
ICONES.update({nm:(lambda nm=nm: lot8(nm)) for nm in LOT8})
ICONES.update({nm:(lambda nm=nm: lot9(nm)) for nm in LOT9})
ICONES.update({nm:(lambda nm=nm: lot10(nm)) for nm in LOT10})
ICONES.update({nm:(lambda nm=nm: lot11(nm)) for nm in LOT11})
ICONES.update({nm:(lambda nm=nm: lot12(nm)) for nm in LOT12})
ICONES.update({nm:(lambda nm=nm: profils(nm)) for nm in PROFILS})
import aisselles   # flèches et chevrons : aisselles vives (2026-12-24)
ICONES.update({nm:(lambda nm=nm,fn=ICONES[nm]: aisselles.vives(nm,fn)) for nm in aisselles.ZONES})
ICONES.update({nm:(lambda nm=nm: aisselles.chevron(nm)) for nm in aisselles.TOURS})
for nom,fn in ICONES.items():
    c,p=fn(); res=[]
    for suf,s in (('',c),('-plein',p)):
        open(os.path.join(OUT,nom+suf+'.svg'),'w').write(s)
        ref=os.path.join(FAM,nom+suf+'.svg'); res.append('identique' if os.path.exists(ref) and open(ref).read()==s else 'DIFFERENT')
    print(f"{nom:28s} contour {res[0]:10s} plein {res[1]}")
for t in glob.glob(os.path.join(ICI,'_t.*')): os.remove(t)
