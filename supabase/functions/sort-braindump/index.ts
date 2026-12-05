import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const MODELS = [
  "gemini-3.5-flash-lite",
  "gemini-3.5-flash",
  "gemini-3-flash",
  "gemini-2.5-flash",
];

async function discoverFlashModel(apiKey: string): Promise<string | null> {
  try {
    const resp = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models?key=${apiKey}`,
    );
    if (!resp.ok) return null;
    const data = await resp.json();
    const models: Array<{ name?: string; supportedGenerationMethods?: string[] }> = data?.models ?? [];
    const usable = models.filter((m) =>
      m.supportedGenerationMethods?.includes("generateContent")
    );
    const flash = usable.find((m) => m.name?.toLowerCase().includes("flash")) ?? usable[0];
    return flash?.name ? flash.name.replace(/^models\//, "") : null;
  } catch {
    return null;
  }
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const apiKey = Deno.env.get("GEMINI_API_KEY")?.trim();
    if (!apiKey) {
      return new Response(
        JSON.stringify({ error: "Missing GEMINI_API_KEY secret" }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const { text } = await req.json();
    if (!text || typeof text !== "string" || text.trim().length === 0) {
      return new Response(
        JSON.stringify({ error: "Field 'text' is required" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const prompt = `You are a deeply empathetic ADHD coach and mental-clarity assistant inside the Focus4Good app.
The user just did a raw braindump (often messy, emotional, unpunctuated, in English, Hindi, or Hinglish).

YOUR JOB:
First, FEEL and UNDERSTAND what the user is emotionally going through and what they actually mean beneath the messy words.
Then, gently organize their mind into 4 clean categories — ALWAYS rewritten concisely in YOUR OWN clear, calm, supportive words (NEVER copy-paste the user's raw sentences or ALL-CAPS lines).

Return ONLY valid JSON with this exact shape:
{
  "tasks": [
    { "title": "Short actionable task (2-5 words)", "estimated_minutes": 30, "priority": "medium" }
  ],
  "feelings": ["Short, empathetic summary of emotion/worry"],
  "ideas": ["Short summary of any creative idea"],
  "notes": ["Short reflection or context (1 concise line each)"]
}

STRICT RULES:
1. "tasks":
   - Extract concrete, actionable steps implied by the user (1 task = 1 specific action; NEVER merge multiple tasks together).
   - Rewrite each task cleanly in simple English (2-5 words, e.g. "Practice DSA problems", "Study for practicals", "Prepare for placements").
   - "estimated_minutes" must be an integer between 5 and 240 (default 25 or 30).
   - "priority" must be one of: "none", "low", "medium", "high".
   - Do NOT put vague feelings ("I don't know what to do", "so much work") into tasks.
2. "feelings":
   - Read between the lines for stress, fear, overwhelm, anxiety, confusion, self-doubt, or excitement.
   - Express each feeling gently in your own concise words (e.g., "Feeling overwhelmed by today's workload", "Worried about placements and landing a job").
3. "ideas":
   - Only include genuine ideas or things to explore, summarized briefly. Return [] if none.
4. "notes":
   - Summarize any remaining non-actionable context briefly in your own words (do NOT repeat feelings or tasks already listed). Return [] if none.

Example input:
"AAJ BAHAUT SAARA KAAM HAI KUCH SAMAJH NI AARA KYA KARU DSA KARNA USKA BHI PADHNA PRACTICAL BHI HAI PLACEMENT AA RAHI HAI MERI JOB NAHI LAGI TOH KYA HOGA ITNA KAAM KAISE KARUNGI M"

Example output:
{
  "tasks": [
    { "title": "Practice DSA problems", "estimated_minutes": 30, "priority": "high" },
    { "title": "Study for practicals", "estimated_minutes": 45, "priority": "high" },
    { "title": "Prepare for placements", "estimated_minutes": 45, "priority": "high" }
  ],
  "feelings": [
    "Feeling overwhelmed and unsure where to start today",
    "Anxious about placements and getting a job"
  ],
  "ideas": [],
  "notes": [
    "Multiple academic and career deadlines are piling up at once"
  ]
}

User braindump:
"""
${text.trim()}
"""`;

    let lastStatus = 502;
    let lastErrorText = "Unknown Gemini error";

    const tryModel = async (model: string) => {
      const geminiResp = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${apiKey}`,
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            contents: [{ parts: [{ text: prompt }] }],
            generationConfig: {
              temperature: 0.3,
              responseMimeType: "application/json",
            },
          }),
        },
      );

      if (!geminiResp.ok) {
        lastStatus = geminiResp.status;
        lastErrorText = await geminiResp.text();
        console.error(`Model ${model} failed (${lastStatus}):`, lastErrorText);
        return null;
      }

      const geminiJson = await geminiResp.json();
      let rawContent: string = geminiJson?.candidates?.[0]?.content?.parts?.[0]?.text ?? "{}";
      rawContent = rawContent
        .replace(/^```json\s*/i, "")
        .replace(/^```\s*/i, "")
        .replace(/```$/i, "")
        .trim();

      const parsed = JSON.parse(rawContent);
      return {
        tasks: Array.isArray(parsed.tasks) ? parsed.tasks : [],
        feelings: Array.isArray(parsed.feelings) ? parsed.feelings : [],
        ideas: Array.isArray(parsed.ideas) ? parsed.ideas : [],
        notes: Array.isArray(parsed.notes) ? parsed.notes : [],
      };
    };

    for (const model of MODELS) {
      const normalized = await tryModel(model);
      if (normalized) {
        return new Response(JSON.stringify(normalized), {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }
    }

    // Auto-discover any active Flash model on this API key if all preset names returned 404
    const discovered = await discoverFlashModel(apiKey);
    if (discovered && !MODELS.includes(discovered)) {
      const normalized = await tryModel(discovered);
      if (normalized) {
        return new Response(JSON.stringify(normalized), {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }
    }

    // Extract clean message from Google's JSON error if available
    let friendlyDetails = lastErrorText;
    try {
      const parsedErr = JSON.parse(lastErrorText);
      friendlyDetails = parsedErr?.error?.message ?? lastErrorText;
    } catch {
      // keep raw text
    }

    return new Response(
      JSON.stringify({
        error: `Gemini API (${lastStatus})`,
        details: friendlyDetails,
      }),
      { status: 502, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    return new Response(
      JSON.stringify({ error: "Edge function exception", details: String(err) }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
