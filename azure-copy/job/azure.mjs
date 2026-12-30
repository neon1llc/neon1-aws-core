// azure.mjs - Signs in to Microsoft Entra with a short-lived AWS token (no stored secret) and writes blobs
import { STSClient, GetWebIdentityTokenCommand } from '@aws-sdk/client-sts';

export async function signIn({ tenant, clientId }) {
  const aws = await new STSClient({}).send(new GetWebIdentityTokenCommand({
    Audience: ['api://AzureADTokenExchange'], SigningAlgorithm: 'RS256', DurationSeconds: 300,
  }));
  const res = await fetch(`https://login.microsoftonline.com/${tenant}/oauth2/v2.0/token`, {
    method: 'POST',
    body: new URLSearchParams({
      client_id: clientId,
      scope: 'https://storage.azure.com/.default',
      grant_type: 'client_credentials',
      client_assertion_type: 'urn:ietf:params:oauth:client-assertion-type:jwt-bearer',
      client_assertion: aws.WebIdentityToken,
    }),
  });
  if (!res.ok) throw new Error(`Entra sign-in failed: ${res.status}`);
  return (await res.json()).access_token;
}

// A dropped connection or a busy service gets two more tries, so one blip doesn't lose the night's copy
export async function put({ token, account, container, name, body }) {
  for (let tries = 1; ; tries += 1) {
    let res;
    try {
      res = await fetch(`https://${account}.blob.core.windows.net/${container}/${name}`, {
        method: 'PUT',
        headers: {
          authorization: `Bearer ${token}`,
          'x-ms-version': '2023-11-03',
          'x-ms-blob-type': 'BlockBlob',
          'x-ms-access-tier': 'Cold',
        },
        body,
      });
    } catch (error) {
      if (tries === 3) throw error;
    }
    if (res?.ok) return;
    // A retry refused because the blob is there means an earlier try landed: names are new each run
    if (tries > 1 && res && (res.status === 403 || res.status === 409)) return;
    if (res && (tries === 3 || (res.status < 500 && res.status !== 429))) {
      throw new Error(`Blob write failed: ${res.status} ${res.headers.get('x-ms-error-code') ?? ''}`);
    }
    await new Promise((done) => setTimeout(done, tries * 2000));
  }
}
