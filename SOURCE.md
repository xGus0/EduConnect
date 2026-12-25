# Codigo-fonte do EduConnect 1.8.3

Projeto educacional independente. O aplicativo Flutter fica em `app/`, o
painel web em `staff-portal/` e as funcoes e migracoes em `supabase/`.

## Desenvolvimento

1. Crie seu proprio ambiente Supabase para desenvolvimento.
2. Em `app/`, execute `flutter pub get` e inicie com:
   ```sh
   flutter run --dart-define=SUPABASE_URL=https://seu-projeto.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_sua_chave
   ```
3. Em `staff-portal/`, configure `VITE_SUPABASE_URL` e `VITE_SUPABASE_ANON_KEY`
   no arquivo local `.env.local`. Execute `npm ci` e `npm run dev`.

Mantenha chaves administrativas e dados reais fora dos arquivos do projeto.
A licenca MIT cobre o codigo original. Dependencias, fontes tipograficas e
outros materiais de terceiros seguem suas licencas.
