function T = lora_toa(PL, SF, BW, CR, n_pre, CRC, IH)
%LORA_TOA LoRa time-on-air (s), Semtech SX127x datasheet / AN1200.13 formula (vectorized).
%   PL payload bytes (PHY payload incl. MAC header), SF 7..12, BW Hz, CR 1..4 (4/5..4/8).
if nargin < 4 || isempty(CR), CR = 1; end
if nargin < 5 || isempty(n_pre), n_pre = 8; end
if nargin < 6 || isempty(CRC), CRC = 1; end
if nargin < 7 || isempty(IH), IH = 0; end
Tsym = (2.^SF) ./ BW;
DE = double(Tsym > 0.016);          % low data-rate optimisation when Tsym > 16 ms
num = 8 .* PL - 4 .* SF + 28 + 16 .* CRC - 20 .* IH;
nsym = 8 + max(ceil(num ./ (4 .* (SF - 2 .* DE))) .* (CR + 4), 0);
T = (n_pre + 4.25) .* Tsym + nsym .* Tsym;
end
