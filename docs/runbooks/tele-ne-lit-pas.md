# La télé ne lit plus (Jellyfin)

Dans l'ordre, du plus courant au plus rare. Écrit le 30/12/2026 d'après
[../media.md](../media.md) ; aucune panne n'a été rejouée devant la télé.

1. **Fermer l'appli Jellyfin de la télé et la rouvrir.** Sinon, éteindre la télé
   en la débranchant une minute.
2. **Le film marche-t-il sur le téléphone**, en Wi-Fi, à l'adresse
   `https://media.sylvain.cloud` ?
   - *Oui* : c'est la télé, étape 3.
   - *Non* : essayer `http://192.168.1.137:8096`. Si cette adresse répond, seule
     l'adresse habituelle est en panne : regarder sur le téléphone ou le PC en
     attendant, et voir la fin de [../media.md](../media.md#en-cas-de-probleme).
     Si rien ne répond, le NAS est éteint ou en panne :
     [disque-nas-mort.md](disque-nas-mort.md).
3. **La télé ne trouve pas le serveur** : dans son appli, l'adresse est
   `https://media.sylvain.cloud:8443`. Si Internet est coupé à la maison, elle
   s'arrête au bout de quelques minutes : mettre `http://192.168.1.137:8096`
   ([internet-coupe.md](internet-coupe.md)).
4. **Un seul film pose problème** (saccades, écran noir, pas de son) :
   - une autre version est-elle proposée ? Prendre **1080p** plutôt que 4K ;
   - couper les sous-titres, ou en choisir d'autres : certains obligent le NAS à
     refaire toute l'image ;
   - pas de son : changer de piste audio, prendre la stéréo ;
   - qualité de l'appli sur **Maximum** ou **Automatique**.
5. **Le téléphone ne propose pas d'envoyer vers la télé** : il faut l'appli
   Jellyfin du Google Play (celle de F-Droid ne sait pas le faire), la même
   box, et l'adresse en `https`. Le plus simple reste l'appli de la télé.

Mot de passe oublié : depuis le téléphone déjà connecté, **Quick Connect** dans
les réglages de Jellyfin, avec le code affiché par la télé.
