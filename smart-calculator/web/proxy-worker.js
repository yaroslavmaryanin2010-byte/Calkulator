// Gemini Proxy для Smart Calculator
// Размещается на Cloudflare Workers (бесплатно)

export default {
  async fetch(request, env, ctx) {
    // CORS для работы с веб-страницы
    if (request.method === 'OPTIONS') {
      return new Response(null, {
        headers: corsHeaders()
      });
    }

    if (request.method !== 'POST') {
      return new Response(JSON.stringify({ error: 'Use POST' }), {
        status: 405,
        headers: { 'Content-Type': 'application/json', ...corsHeaders() }
      });
    }

    try {
      const { image, prompt } = await request.json();

      if (!image || !prompt) {
        return new Response(JSON.stringify({ error: 'Missing image or prompt' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      // API ключ хранится в переменных окружения Worker'а
      const apiKey = env.GEMINI_API_KEY;
      if (!apiKey) {
        return new Response(JSON.stringify({ error: 'API key not configured' }), {
          status: 500,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      // Формируем запрос к Gemini API
      const geminiResponse = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=${apiKey}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            contents: [{
              parts: [
                { text: prompt },
                {
                  inline_data: {
                    mime_type: 'image/jpeg',
                    data: image
                  }
                }
              ]
            }],
            generationConfig: {
              temperature: 0.1,
              maxOutputTokens: 2048
            }
          })
        }
      );

      if (!geminiResponse.ok) {
        const error = await geminiResponse.json();
        return new Response(JSON.stringify({
          error: error.error?.message || 'Gemini API error'
        }), {
          status: geminiResponse.status,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      const data = await geminiResponse.json();

      // Извлекаем текст ответа
      const solution = data.candidates?.[0]?.content?.parts?.[0]?.text || 'Не удалось получить ответ';

      return new Response(JSON.stringify({ solution }), {
        headers: { 'Content-Type': 'application/json', ...corsHeaders() }
      });

    } catch (error) {
      return new Response(JSON.stringify({ error: error.message }), {
        status: 500,
        headers: { 'Content-Type': 'application/json', ...corsHeaders() }
      });
    }
  }
};

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type'
  };
}
