function u = hash_u(a, b)
%HASH_U Deterministic uniform [0,1) from two non-negative integer keys (vectorized).
%   MurmurHash3 32-bit finalizer (fmix32) applied to a mixed key, computed in exact
%   32-bit integer arithmetic (16-bit split multiplication, bitxor/bitshift on uint32),
%   so a microcontroller with 32-bit integers produces identical values.
x = mod(double(a) .* 2654435761 + double(b) .* 40503 + 12345, 4294967296);
x = mod(x + mul32(mod(double(b), 4294967296), 2246822519), 4294967296);
x = xr(x, 16); x = mul32(x, 2246822507);     % 0x85ebca6b
x = xr(x, 13); x = mul32(x, 3266489909);     % 0xc2b2ae35
x = xr(x, 16);
u = x ./ 4294967296;
end

function y = mul32(x, c)
hi = floor(x ./ 65536); lo = mod(x, 65536);
y = mod(mod(hi .* c, 65536) .* 65536 + lo .* c, 4294967296);
end

function y = xr(x, s)
ux = uint32(x);
y = double(bitxor(ux, bitshift(ux, -s)));
end
