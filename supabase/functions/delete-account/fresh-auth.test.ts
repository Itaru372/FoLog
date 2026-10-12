import { hasFreshWebAuthentication } from "./fresh-auth.ts";
const assert = (value: boolean) => {
  if (!value) throw new Error("assertion failed");
};
Deno.test("only recent verified web authentication authorizes deletion", () => {
  for (const method of ["passkey", "otp", "magiclink", "email/signup"]) {
    assert(
      hasFreshWebAuthentication({ amr: [{ method, timestamp: 900 }] }, 1000),
    );
  }
  for (const method of ["token_refresh", "password", "anonymous", "oauth"]) {
    assert(
      !hasFreshWebAuthentication({ amr: [{ method, timestamp: 1000 }] }, 1000),
    );
  }
  assert(
    !hasFreshWebAuthentication(
      { amr: [{ method: "passkey", timestamp: 699 }] },
      1000,
    ),
  );
  assert(
    !hasFreshWebAuthentication({
      amr: [{ method: "passkey", timestamp: 1031 }],
    }, 1000),
  );
  assert(
    !hasFreshWebAuthentication({
      is_anonymous: true,
      amr: [{ method: "otp", timestamp: 1000 }],
    }, 1000),
  );
  for (
    const amr of [null, "passkey", [null], [{
      method: "passkey",
      timestamp: "1000",
    }], [{ method: "passkey", timestamp: NaN }]]
  ) assert(!hasFreshWebAuthentication({ amr }, 1000));
});
