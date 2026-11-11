import {getMsg91Config} from "../config";

/**
 * Send WhatsApp OTP via MSG91.
 * Never log the OTP value.
 */
export async function sendMsg91WhatsAppOtp(phoneNumber: string, otp: string): Promise<void> {
  const {authKey, integratedNumber, templateName} = getMsg91Config();

  const body = {
    integrated_number: integratedNumber,
    content_type: "template",
    payload: {
      messaging_product: "whatsapp",
      type: "template",
      template: {
        name: templateName,
        language: {code: "en", policy: "deterministic"},
        namespace: null,
        to_and_components: [
          {
            to: [phoneNumber],
            components: {
              body_1: {type: "text", value: otp},
              button_1: {subtype: "url", type: "text", value: otp},
            },
          },
        ],
      },
    },
  };

  const response = await fetch(
    "https://control.msg91.com/api/v5/whatsapp/whatsapp-outbound-message/bulk/",
    {
      method: "POST",
      headers: {
        accept: "application/json",
        "Content-Type": "application/json",
        authkey: authKey,
      },
      body: JSON.stringify(body),
    },
  );

  const text = await response.text();
  let json: {type?: string; message?: string; error?: string} = {};
  try {
    json = JSON.parse(text) as typeof json;
  } catch {
    // non-JSON body
  }

  if (response.status !== 200 || json.type === "error") {
    // Do not include OTP in error messages.
    console.error("[msg91] send failed status=", response.status);
    throw new Error(json.message || json.error || "Failed to send WhatsApp OTP.");
  }
}
