// NEXORA — configuration publique Supabase.
// La publishable key est conçue pour être utilisée côté navigateur.
// Ne jamais placer une secret key ou service_role ici.
window.NEXORA_SUPABASE_URL = "https://aaiicdvebsriqpjxngct.supabase.co";
window.NEXORA_SUPABASE_PUBLISHABLE_KEY = "sb_publishable_Paljq4dlRxpc6sLMVGmtNw_VCOo_jxQ";

if (window.supabase?.createClient) {
  window.nexoraSupabase = window.supabase.createClient(
    window.NEXORA_SUPABASE_URL,
    window.NEXORA_SUPABASE_PUBLISHABLE_KEY
  );
  window.nexoraSupabase.auth.getSession().then(({ error }) => {
    if (error) console.error("NEXORA Supabase:", error.message);
    else console.info("NEXORA: client Supabase initialisé.");
  });
} else {
  console.error("NEXORA: bibliothèque Supabase non chargée.");
}
