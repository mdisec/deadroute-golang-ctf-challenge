
# DEADROUTE - SALDIRI SENARYOSU (GORSEL ANLATIM)


## 1. BUYUK RESIM: Saldiri Zinciri

```
  SALDIRGAN                          SUNUCU (:4445)                    DOSYA SISTEMI
  =========                          ==============                    =============

  Adim 1: Race Condition
  ~~~~~~~~~~~~~~~~~~~~~~
  ┌─────────────────┐    HTTP GET /          ┌──────────────┐
  │  Ayni anda 50   │──────────────────────> │  Router      │
  │  tane public    │──────────────────────> │  her istek   │
  │  istek gonder   │──────────────────────> │  icin slice  │
  │  (GET /)        │──────────────────────> │  append yapar│
  └─────────────────┘                        │              │
                                             │  BACKING     │
  ┌─────────────────┐    HTTP GET            │  ARRAY       │
  │  Ayni anda 50   │   /admin/login-token   │  KIRLENIYOR! │
  │  tane token     │──────────────────────> │              │──── LocalHostOnly
  │  istegi gonder  │──────────────────────> │  Middleware  │     BYPASS edildi!
  │                 │──────────────────────> │  zinciri     │
  └─────────────────┘                        │  bozuldu!    │
                                             └──────┬───────┘
                                                    │
                                                    v
                                             ┌──────────────┐
                                             │ LoginToken() │
                                             │ token doner: │
                                             │ "a8f3...c7b" │
                                             └──────┬───────┘
                                                    │
                          <─────────────────────────┘
                          HTTP 200
                          Body: a8f3...c7b (64 hex char)


  Adim 2: Auth Token ile Giris
  ~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  ┌─────────────────┐    HTTP GET /admin     ┌──────────────┐
  │  Cookie:        │──────────────────────> │  RequireAuth │
  │  santa_auth=    │                        │  cookie'yi   │
  │  a8f3...c7b     │                        │  dogrular    │──── GECERLI!
  └─────────────────┘                        └──────┬───────┘
                                                    │
                          <─────────────────────────┘
                          HTTP 200 (Admin Panel)


  Adim 3: Path Traversal ile Flag Okuma
  ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  ┌─────────────────┐    HTTP GET            ┌──────────────┐     ┌──────────┐
  │  Cookie:        │  /admin/notes/read     │  ReadNote()  │     │          │
  │  santa_auth=    │  ?id=....//....//      │              │     │ /flag.txt│
  │  a8f3...c7b     │      flag.txt          │  sanitize:   │     │          │
  │                 │──────────────────────> │  ....//....//│────>│ fake     │
  └─────────────────┘                        │   -> ../../  │     │ {flag}   │
                                             │              │     │          │
                          <──────────────────│  filepath    │<────│          │
                          HTTP 200           │  .Join =     │     └──────────┘
                          {"title":          │  ../flag.txt │
                           "fake{flag}"}     └──────────────┘
```


## 2. GO SLICE RACE CONDITION - BELLEK SEVIYESINDE NE OLUYOR?

```
  ╔═══════════════════════════════════════════════════════════════════════╗
  ║                    GO SLICE INTERNALS                                ║
  ╠═══════════════════════════════════════════════════════════════════════╣
  ║                                                                     ║
  ║  Go'da slice = { pointer, length, capacity }                        ║
  ║                                                                     ║
  ║  mws := r.mws  -->  POINTER KOPYALANIR, ARRAY PAYLASIMLI KALIR!    ║
  ║                                                                     ║
  ╚═══════════════════════════════════════════════════════════════════════╝


  BASLANGIC DURUMU (uygulama baslarken):
  =======================================

  r.mws slice header:
  ┌──────────┬────────┬──────────┐
  │ ptr: 0x1 │ len: 3 │ cap: 4   │    <-- cap=4 cunku Go 2->4 seklinde buyutur
  └────┬─────┴────────┴──────────┘
       │
       v
  BACKING ARRAY (bellekte tek bir blok):
  ┌─────────────┬─────────────┬─────────────┬─────────────┐
  │   index 0   │   index 1   │   index 2   │   index 3   │
  │  LogMW      │  AntiXSS    │  CSPProtect  │  (BOS)      │
  │             │             │             │  ama tahsis  │
  │             │             │             │  edilmis!    │
  └─────────────┴─────────────┴─────────────┴─────────────┘
       ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^  ^^^^^^^^^^^^^
              len=3 (kullanilan)               cap'e kadar
                                               bos yer var


  REQUEST GELDIGINDE - NORMAL SENARYO:
  =====================================

  Route: GET /admin/login-token  [LocalHostOnly, LoginToken]

  ┌─ Goroutine A ──────────────────────────────────────────────────────────┐
  │                                                                        │
  │  1) mws := r.mws                                                      │
  │     ┌──────────┬────────┬──────────┐                                   │
  │     │ ptr: 0x1 │ len: 3 │ cap: 4   │  <-- AYNI pointer, AYNI array    │
  │     └──────────┴────────┴──────────┘                                   │
  │                                                                        │
  │  2) mws = append(mws, LocalHostOnly)                                   │
  │                                                                        │
  │     BACKING ARRAY:                                                     │
  │     ┌───────────┬───────────┬───────────┬────────────────┐             │
  │     │  LogMW    │  AntiXSS  │  CSP      │ LocalHostOnly  │             │
  │     │  index 0  │  index 1  │  index 2  │ index 3        │             │
  │     └───────────┴───────────┴───────────┴────────────────┘             │
  │     mws = {ptr: 0x1, len: 4, cap: 4}                                  │
  │                                                                        │
  │  3) mws = append(mws, LoginTokenMW)                                    │
  │     len(4) == cap(4) --> KAPASITE DOLDU!                               │
  │     --> YENI ARRAY tahsis edilir (cap: 8)                              │
  │     --> Eski array'den index 0-3 KOPYALANIR                            │
  │                                                                        │
  │     YENI BACKING ARRAY (0x2):                                          │
  │     ┌─────────┬─────────┬─────────┬───────────────┬──────────────┬...  │
  │     │ LogMW   │ AntiXSS │ CSP     │ LocalHostOnly │ LoginTokenMW │     │
  │     │    0    │    1    │    2    │      3        │      4       │     │
  │     └─────────┴─────────┴─────────┴───────────────┴──────────────┘     │
  │                                                                        │
  │  4) Middleware zinciri olustur (sondan basa):                          │
  │     Log -> AntiXSS -> CSP -> LocalHostOnly -> LoginToken               │
  │                                ^^^^^^^^^^^^^^                          │
  │                                IP kontrolu yapar                       │
  │                                127.0.0.1 degilse --> 403 Forbidden     │
  └────────────────────────────────────────────────────────────────────────┘

  Sonuc: Disaridan gelen istek 403 alir. GUVENLI.


  REQUEST GELDIGINDE - RACE CONDITION SENARYOSU:
  ===============================================

  ┌─ Goroutine A (GET /admin/login-token) ────────────────────────────────┐
  │                                                                        │
  │  1) mws := r.mws     {ptr: 0x1, len: 3, cap: 4}                      │
  │                                                                        │
  │  2) append(mws, LocalHostOnly)                                         │
  │     Backing Array 0x1:                                                 │
  │     ┌─────────┬─────────┬─────────┬───────────────┐                    │
  │     │ LogMW   │ AntiXSS │ CSP     │ LocalHostOnly │ <-- index 3'e yaz │
  │     └─────────┴─────────┴─────────┴───────────────┘                    │
  │                                                                        │
  │  ┌─────────────────────────────────────────────────────────────────┐   │
  │  │  !!! TAM BU ANDA Goroutine B ARAYA GIRER !!!                   │   │
  │  └─────────────────────────────────────────────────────────────────┘   │
  │                                                                        │
  └─── (Goroutine A burada bekliyor / yavasliyor) ────────────────────────┘

       ┌─ Goroutine B (GET /) ──────────────────────────────────────┐
       │                                                             │
       │  1) mws := r.mws     {ptr: 0x1, len: 3, cap: 4}          │
       │                        ^^^^                                │
       │                        AYNI BACKING ARRAY!                 │
       │                                                             │
       │  2) append(mws, PublicNotesPageMW)                         │
       │     Backing Array 0x1:                                     │
       │     ┌─────────┬─────────┬─────────┬─────────────────┐     │
       │     │ LogMW   │ AntiXSS │ CSP     │ PublicNotesPage │     │
       │     └─────────┴─────────┴─────────┴─────────────────┘     │
       │                                     ^^^^^^^^^^^^^^^^       │
       │                      index 3 UZERINE YAZILDI!              │
       │                      LocalHostOnly SILINDI!                │
       │                                                             │
       └─────────────────────────────────────────────────────────────┘

  ┌─ Goroutine A (devam ediyor) ──────────────────────────────────────────┐
  │                                                                        │
  │  3) append(mws, LoginTokenMW)                                          │
  │     cap doldu -> YENI ARRAY tahsis et                                  │
  │     index 0-3'u ESKi array'den KOPYALA                                 │
  │                                                                        │
  │     AMA INDEX 3 ARTIK LocalHostOnly DEGIL!                             │
  │                                                                        │
  │     YENI BACKING ARRAY (0x2):                                          │
  │     ┌─────────┬─────────┬─────────┬──────────────────┬──────────────┐  │
  │     │ LogMW   │ AntiXSS │ CSP     │ PublicNotesPage  │ LoginTokenMW │  │
  │     │    0    │    1    │    2    │       3          │      4       │  │
  │     └─────────┴─────────┴─────────┴──────────────────┴──────────────┘  │
  │                                     ^^^^^^^^^^^^^^^^^                   │
  │                                     YANLIS MIDDLEWARE!                  │
  │                                                                        │
  │  4) Middleware zinciri:                                                 │
  │     Log -> AntiXSS -> CSP -> PublicNotesPage -> LoginToken             │
  │                               ^^^^^^^^^^^^^^^                          │
  │                               IP KONTROLU YOK!                         │
  │                               Sadece HTML sayfasi renderlar            │
  │                               ve NEXT'i cagirir                        │
  │                                                                        │
  │  5) LoginToken() calisir --> TOKEN DONER!                              │
  │                                                                        │
  └────────────────────────────────────────────────────────────────────────┘

  Sonuc: Disaridan gelen istek 200 + token alir. BYPASS BASARILI!
```


## 3. PATH TRAVERSAL - SANITIZASYON BYPASS

```
  ╔═══════════════════════════════════════════════════════════════════════╗
  ║  ZAYIF SANITIZASYON:  strings.ReplaceAll(noteID, "../", "")         ║
  ║  Tek geciste "../" patternlerini siler. Recursive DEGILDIR!          ║
  ╚═══════════════════════════════════════════════════════════════════════╝


  INPUT:   ....//....//flag.txt
           ^^^^^^^^^^^^^^^^^^^^

  Karakter karakter bakalim:
  ┌───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┐
  │ . │ . │ . │ . │ / │ / │ . │ . │ . │ . │ / │ / │ f │ l │ a │ g │ . │ t │ x │ t │
  │ 0 │ 1 │ 2 │ 3 │ 4 │ 5 │ 6 │ 7 │ 8 │ 9 │10 │11 │12 │13 │14 │15 │16 │17 │18 │19 │
  └───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┘

  ReplaceAll "../" ararken (soldan saga):

  Pozisyon 0:  . . .  --> "../" degil (ucuncu karakter '/' degil '.')
  Pozisyon 1:  . . .  --> "../" degil
  Pozisyon 2:  . . /  --> "../" BULUNDU! ✓  SIL!
               ~~~~~
  Pozisyon 5'ten devam (silinen kismi atla):
  Pozisyon 5:  / . .  --> "../" degil
  Pozisyon 6:  . . .  --> "../" degil
  Pozisyon 7:  . . .  --> "../" degil
  Pozisyon 8:  . . /  --> "../" BULUNDU! ✓  SIL!
               ~~~~~

  Silme islemi sonrasi kalan karakterler:
  ┌───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┐
  │ . │ . │ / │ . │ . │ / │ f │ l │ a │ g │ . │ t │ x │ t │
  └───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┘
    ^   ^   ^   ^   ^   ^
    0   1   5   6   7   11  (orijinal pozisyonlar)

  SONUC:  ../../flag.txt
          ^^^^^^^^^^^^^^
          Hedef dizinden 2 ust dizine cik!


  DOSYA YOLU HESAPLAMASI:
  =======================

  filepath.Join("notes", "../../flag.txt")

       /app/notes/../../flag.txt
       │         │
       │         └─ notes/ dizinine gir
       │
       └─ Uygulama /app'den calisiyor

  Normalizasyon:
       /app/notes/../..flag.txt
            ^^^^^  ^^
            notes + .. = /app   (bir ust dizin)

       /app/../flag.txt
        ^^^ ^^
        app + .. = /     (bir ust dizin daha)

       /flag.txt   <-- HEDEFE ULASTIK!


  KARSILASTIRMA - PUBLIC vs ADMIN ENDPOINT:
  ==========================================

  PUBLIC endpoint (/notes/read):           ADMIN endpoint (/admin/notes/read):
  ┌─────────────────────────────┐          ┌──────────────────────────────────┐
  │                             │          │                                  │
  │  if strings.Contains(       │          │  noteID = strings.ReplaceAll(    │
  │      noteID, ".."           │          │      noteID, "../", ""           │
  │  )                          │          │  )                               │
  │                             │          │                                  │
  │  ".." ICERIYOR MU?          │          │  "../" PATTERNINI SIL            │
  │  --> BYPASS EDILEMEZ!       │          │  --> TEK GECIS, BYPASS EDILIR!   │
  │                             │          │                                  │
  │  ....// icinde ".." var mi? │          │  ....// icindeki "../" sil:      │
  │  --> EVET! --> 400 Bad Req  │          │  --> ../ kalir --> GECTI!        │
  │                             │          │                                  │
  └─────────────────────────────┘          └──────────────────────────────────┘
        GUVENLI ✓                                ZAYIF ✗
```


## 4. TAM SALDIRI ZAMAN CIZGISI (TIMELINE)

```
  Zaman
    │
    │   SALDIRGAN                             SUNUCU
    │   =========                             ======
    │
    ├── T0: Keşif
    │   │
    │   ├── GET /                ──────────>  200 OK (public sayfa)
    │   ├── GET /admin           ──────────>  303 Redirect /login
    │   ├── GET /admin/login-token ────────>  403 Forbidden
    │   │                                     (LocalHostOnly engelledi)
    │   │
    │   │   "Hmm, token lazim ama localhost'a kilitli.
    │   │    Router custom yazilmis, Go slice bug'i var mi?"
    │   │
    │
    ├── T1: Race Condition Saldirisi Baslar
    │   │
    │   │   ┌─────────── Thread Pool (50 thread) ───────────┐
    │   │   │                                                │
    │   │   │  Thread 1:  GET /                              │
    │   │   │  Thread 2:  GET /admin/login-token             │
    │   │   │  Thread 3:  GET /                              │
    │   │   │  Thread 4:  GET /admin/login-token             │
    │   │   │  Thread 5:  GET /                              │
    │   │   │  ...        ...                                │
    │   │   │  Thread 49: GET /                              │
    │   │   │  Thread 50: GET /admin/login-token             │
    │   │   │                                                │
    │   │   └────────────────────────────────────────────────┘
    │   │
    │   │   Sunucu tarafinda:
    │   │   ┌──────────────────────────────────────┐
    │   │   │  Goroutine A: GET /                  │
    │   │   │    append -> array[3] = NotesPage    │──┐
    │   │   │                                      │  │  AYNI ANDA
    │   │   │  Goroutine B: GET /admin/login-token │  │  AYNI BELLEK
    │   │   │    append -> array[3] = LocalHost    │──┘  ADRESINE
    │   │   │    append -> KOPYALA (array[3] = ?) │     YAZIYORLAR!
    │   │   └──────────────────────────────────────┘
    │   │
    │   │   Cogu deneme: 403 (race tutmadi, LocalHostOnly kopyalandi)
    │   │   Cogu deneme: 403
    │   │   Cogu deneme: 403
    │   │   ...
    │   │
    │
    ├── T2: Race Condition TUTTU!
    │   │
    │   │   GET /admin/login-token  ──────────>  200 OK !!!!
    │   │                           <──────────  Body: "a8f3b1...c7b2e9"
    │   │
    │   │   Token elde edildi: a8f3b1...c7b2e9 (64 hex karakter)
    │   │
    │
    ├── T3: Token ile Admin Girisi
    │   │
    │   │   GET /admin
    │   │   Cookie: santa_auth=a8f3b1...c7b2e9
    │   │                                ──────────>  RequireAuth:
    │   │                                              cookie dogrulandi!
    │   │                                <──────────  200 OK (Admin Panel)
    │   │
    │   │   Admin paneline erisim saglandi!
    │   │
    │
    ├── T4: Path Traversal ile Flag Okuma
    │   │
    │   │   GET /admin/notes/read?id=....//....//flag.txt
    │   │   Cookie: santa_auth=a8f3b1...c7b2e9
    │   │
    │   │                                ──────────>  ReadNote():
    │   │                                              1. Auth OK ✓
    │   │                                              2. Sanitize:
    │   │                                                 ....//....//flag.txt
    │   │                                                 --> ../../flag.txt
    │   │                                              3. filepath.Join:
    │   │                                                 notes/../../flag.txt
    │   │                                                 --> ../flag.txt
    │   │                                              4. ReadFile("../flag.txt")
    │   │                                                 --> /flag.txt OKUNDU!
    │   │
    │   │                                <──────────  200 OK
    │   │                                              {"title":"fake{flag}"}
    │   │
    │   │
    │   │   ╔═══════════════════════════════════╗
    │   │   ║                                   ║
    │   │   ║   FLAG ELDE EDILDI: fake{flag}    ║
    │   │   ║                                   ║
    │   │   ╚═══════════════════════════════════╝
    │   │
    v
```


## 5. NEDEN CALISIYOR? - TEK GORSEL OZET

```
  ┌──────────────────────────────────────────────────────────────────────┐
  │                                                                      │
  │  Go'da  "mws := r.mws"  GERCEK BIR KOPYA DEGILDIR!                 │
  │                                                                      │
  │  ┌─────────┐         ┌─────────────────────────────────────┐        │
  │  │ r.mws   │────────>│  [LogMW] [AntiXSS] [CSP] [  ?  ]   │        │
  │  └─────────┘    ┌───>│         BACKING ARRAY               │        │
  │  ┌─────────┐    │    └─────────────────────────────────────┘        │
  │  │ mws (A) │────┘              index 3'e                            │
  │  └─────────┘              HERKES YAZABILIYOR!                       │
  │  ┌─────────┐    │                                                    │
  │  │ mws (B) │────┘    Goroutine A: array[3] = LocalHostOnly         │
  │  └─────────┘         Goroutine B: array[3] = PublicNotesPage        │
  │                                                                      │
  │  Kim son yazarsa O KAZANIR --> Race Condition!                       │
  │                                                                      │
  │  ┌─────────────────────────────────────────────────────────────┐    │
  │  │  COZUM: Gercek kopya olustur!                               │    │
  │  │                                                             │    │
  │  │  mws := make([]Middleware, len(r.mws))                      │    │
  │  │  copy(mws, r.mws)                                          │    │
  │  │  // Artik mws'in KENDI backing array'i var                  │    │
  │  │  // Baska goroutine'ler bunu kirletemez                     │    │
  │  └─────────────────────────────────────────────────────────────┘    │
  │                                                                      │
  └──────────────────────────────────────────────────────────────────────┘
```
