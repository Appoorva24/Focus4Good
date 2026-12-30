import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ success: false, error: "Method not allowed" }, 405);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

    if (!supabaseUrl || !supabaseAnonKey || !serviceRoleKey) {
      console.error("delete-account: missing required Supabase environment variables");
      return jsonResponse(
        { success: false, error: "Server configuration missing for account deletion." },
        500,
      );
    }

    const authHeader = req.headers.get("Authorization");
    if (!authHeader || !authHeader.startsWith("Bearer ")) {
      return jsonResponse(
        { success: false, error: "Missing or invalid authorization header." },
        401,
      );
    }

    // Verify caller identity from the JWT — never trust a user_id from the request body.
    const userClient = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: { user }, error: userError } = await userClient.auth.getUser();
    if (userError || !user) {
      return jsonResponse(
        { success: false, error: "Your session is invalid or expired. Please sign in again." },
        401,
      );
    }

    const userId = user.id;

    // Service-role client lives strictly on the server.
    const adminClient = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // Delete strictly user-owned rows in dependency order.
    // All deletes are idempotent (0 rows affected is not an error), so if a transient
    // failure occurs before auth user deletion, the user can safely retry the request.
    //
    // Verified ON DELETE CASCADE relationships:
    // - task_completions.task_id -> tasks.id
    // - post_comments.post_id, post_likes.post_id, saved_posts.post_id -> posts.id
    // - communities.creator_id -> profiles.id
    // - user-owned rows -> profiles.id
    //
    // Shared tables (community_categories, ngos, volunteer_events, asmr_sounds, task_categories)
    // are intentionally preserved.
    const userOwnedDeletes: Array<{ table: string; column: string }> = [
      { table: "focus_sessions", column: "user_id" },
      { table: "tasks", column: "user_id" },
      { table: "brain_dump_entries", column: "user_id" },
      { table: "brain_dump_folders", column: "user_id" },
      { table: "breathing_sessions", column: "user_id" },
      { table: "jpmr_sessions", column: "user_id" },
      { table: "guided_meditation_sessions", column: "user_id" },
      { table: "asmr_favourites", column: "user_id" },
      { table: "user_progress", column: "user_id" },
      { table: "user_settings", column: "user_id" },
      { table: "volunteer_registrations", column: "user_id" },
      { table: "post_likes", column: "user_id" },
      { table: "post_comments", column: "user_id" },
      { table: "saved_posts", column: "user_id" },
      { table: "posts", column: "author_id" },
      { table: "community_members", column: "user_id" },
      { table: "profiles", column: "id" },
    ];

    for (const { table, column } of userOwnedDeletes) {
      const { error } = await adminClient
        .from(table)
        .delete()
        .eq(column, userId);

      if (error) {
        console.error(`delete-account: failed deleting from '${table}'`, error);
        return jsonResponse(
          { success: false, error: `Failed to delete user data from ${table}: ${error.message}` },
          500,
        );
      }
    }

    // Delete the auth user only after all associated user data cleanup succeeds.
    const { error: deleteError } = await adminClient.auth.admin.deleteUser(userId);
    if (deleteError) {
      console.error("delete-account: failed deleting auth user", deleteError);
      return jsonResponse(
        { success: false, error: `Failed to delete authentication account: ${deleteError.message}` },
        500,
      );
    }

    return jsonResponse({ success: true }, 200);
  } catch (err) {
    const message = err instanceof Error ? err.message : "Unexpected server error";
    console.error("delete-account: unexpected error", err);
    return jsonResponse({ success: false, error: message }, 500);
  }
});
