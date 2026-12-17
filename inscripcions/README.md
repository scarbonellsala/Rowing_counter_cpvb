# Inscripcions als entrenaments de rem · CPVB

App web perquè els bogadors i bogadores s'apuntin a les sortides, amb llista d'espera, passar llista al moll i estadístiques d'assistència.

- Cada sortida té la seva llista: donar-se de baixa d'un dia no toca els altres.
- Places màximes i llista d'espera automàtica: si algú es dona de baixa, entra el primer en espera.
- La timonera o l'entrenador marca qui ha vingut i qui no s'ha presentat, i pot afegir qui ha vingut sense apuntar-se.
- Falta = no presentar-se sense avisar, o donar-se de baixa massa tard tenint plaça. Les regles i la penalització (anar al final de la llista) es canvien des de l'app.
- Exportació a CSV per analitzar-ho amb R: `read.csv("assistencia.csv")`.
- L'app és tancada: cal compte i que l'administradora l'aprovi. Sense entrar no es veu cap nom. Al codi no hi ha cap dada; tot és a la base de dades (Supabase), protegit per regles de seguretat.

Rols: **Remer/a** (s'apunta), **Timoner/a** (també passa llista i veu l'assistència), **Administradora** (ho controla tot), **Sense accés** (pendent o retirat).

## Posar-la en marxa (una sola vegada, uns 15 minuts)

1. **Crea el projecte de base de dades.** Ves a [supabase.com](https://supabase.com), entra amb el teu compte de GitHub i crea un projecte nou (pla gratuït). Nom: `inscripcions-rem-cpvb`. Regió: una d'Europa (p. ex. *Central EU / Frankfurt*). Guarda la contrasenya de la base de dades en un lloc segur.
2. **Crea les taules.** Al menú de l'esquerra, *SQL Editor* → *New query*. Copia tot el fitxer [`schema.sql`](schema.sql), enganxa'l i prem *Run*. Ha de dir *Success*. Fes el mateix amb [`../supabase/prova_codis.sql`](../supabase/prova_codis.sql) (els codis de prova del comptador de palades, que fa servir el mateix projecte).
3. **Treu la confirmació per correu.** *Authentication* → *Sign In / Providers* → *Email*: desactiva **Confirm email** i desa. (El correu gratuït de Supabase només envia uns pocs correus per hora; així ningú es queda esperant. La seguretat la dona el fet que tu has d'aprovar cada persona.)
4. **Adreça de l'app.** *Authentication* → *URL Configuration* → *Site URL*: `https://scarbonellsala.github.io/Rowing_counter_cpvb/inscripcions/`. Afegeix-la també a *Redirect URLs*. Serveix per als enllaços de "He oblidat la contrasenya".
5. **Connecta l'app.** *Project Settings* → *API Keys* (o *Data API*): copia la **Project URL** i la clau **publishable** (o *anon*). Mai la *secret* / *service_role*. A GitHub, obre `inscripcions/config.js`, prem el llapis, enganxa-les entre les cometes i fes *Commit changes*.
6. **Crea el teu compte primer.** Obre https://scarbonellsala.github.io/Rowing_counter_cpvb/inscripcions/ i fes *Crear compte*. **La primera persona que es registra és l'administradora**, així que fes-ho abans de passar l'enllaç a ningú.
7. **Passa l'enllaç al grup.** Cada persona crea el seu compte i tu l'aproves a *Gestió*. Al mòbil es pot afegir a la pantalla d'inici.

## Bo de saber

- El pla gratuït de Supabase posa el projecte en pausa si passa una setmana sense que ningú l'obri. Si passa, entra a supabase.com i prem *Restore*. Amb ús setmanal no hauria de passar.
- Els noms i correus són dades personals: és bona idea que el club avisi els remers que es guarden per gestionar els entrenaments, i esborrar els comptes de qui deixi el club (*Authentication* → *Users*).
- Si canvies `schema.sql` més endavant, el pots tornar a executar: no esborra dades.

## Drets d'autor

© 2026 SílviaCS. Tots els drets reservats. Vegeu [LICENSE](../LICENSE).
