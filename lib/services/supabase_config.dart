/// Trideta's Supabase project. The anon key is public by design (it ships in
/// every app and web build); the database rules (RLS) protect the data.
///
/// Use [supabaseAnonKey] wherever a raw `apikey` header is needed for a
/// direct HTTP call. `client.rest.headers` does NOT contain the key (the
/// Supabase client adds it per request), so reading it from there fails.
const String supabaseUrl = 'https://tkuupmyrodazfrrembsc.supabase.co';
const String supabaseAnonKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRrdXVwbXlyb2RhemZycmVtYnNjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzA2MzE2MTAsImV4cCI6MjA4NjIwNzYxMH0.D46NbF3tu7Eaq2HreH4auh0flNNggubZZdKs9xgZQ4k';
