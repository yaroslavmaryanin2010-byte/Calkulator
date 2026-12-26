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
      return new Response(JSON.stringify({ error: 'Use POST method' }), {
        status: 405,
        headers: { 'Content-Type': 'application/json', ...corsHeaders() }
      });
    }

    try {
      // Проверяем Content-Type
      const contentType = request.headers.get('Content-Type') || '';
      if (!contentType.includes('application/json')) {
        return new Response(JSON.stringify({ error: 'Content-Type must be application/json' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      let body;
      try {
        body = await request.json();
      } catch (e) {
        return new Response(JSON.stringify({ error: 'Invalid JSON body' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      const { image, prompt } = body;

      // Валидация входных данных
      if (!image) {
        return new Response(JSON.stringify({ error: 'Missing required field: image' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      if (!prompt) {
        return new Response(JSON.stringify({ error: 'Missing required field: prompt' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      // Проверка размера изображения (base64 ~4/3 от бинарного размера)
      // Ограничиваем ~10MB бинарных данных = ~13.3MB base64
      const MAX_BASE64_SIZE = 14 * 1024 * 1024; // 14 MB
      if (image.length > MAX_BASE64_SIZE) {
        return new Response(JSON.stringify({
          error: 'Image too large. Maximum size is 10MB'
        }), {
          status: 413,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      // Проверка валидности base64
      if (!/^[A-Za-z0-9+/=]+$/.test(image)) {
        return new Response(JSON.stringify({ error: 'Invalid base64 image data' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      // API ключ хранится в переменных окружения Worker'а
      const apiKey = env.GEMINI_API_KEY;
      if (!apiKey) {
        console.error('GEMINI_API_KEY not configured');
        return new Response(JSON.stringify({ error: 'API key not configured on server' }), {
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
        let errorMessage = 'Gemini API error';
        try {
          const error = await geminiResponse.json();
          errorMessage = error.error?.message || errorMessage;
        } catch (e) {
          // Если не удалось распарсить JSON ошибки
          errorMessage = `Gemini API error: ${geminiResponse.status}`;
        }

        return new Response(JSON.stringify({ error: errorMessage }), {
          status: geminiResponse.status,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      const data = await geminiResponse.json();

      // Извлекаем текст ответа с проверкой структуры
      const solution = data.candidates?.[0]?.content?.parts?.[0]?.text;

      if (!solution) {
        // Проверяем причину отсутствия ответа
        const finishReason = data.candidates?.[0]?.finishReason;
        if (finishReason === 'SAFETY') {
          return new Response(JSON.stringify({
            error: 'Запрос отклонён по соображениям безопасности'
          }), {
            status: 400,
            headers: { 'Content-Type': 'application/json', ...corsHeaders() }
          });
        }

        return new Response(JSON.stringify({
          error: 'Не удалось получить ответ от AI',
          details: data
        }), {
          status: 500,
          headers: { 'Content-Type': 'application/json', ...corsHeaders() }
        });
      }

      return new Response(JSON.stringify({ solution }), {
        headers: { 'Content-Type': 'application/json', ...corsHeaders() }
      });

    } catch (error) {
      console.error('Worker error:', error);
      return new Response(JSON.stringify({
        error: 'Internal server error',
        message: error.message
      }), {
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
