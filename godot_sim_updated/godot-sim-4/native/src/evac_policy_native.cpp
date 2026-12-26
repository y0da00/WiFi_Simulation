#include "evac_policy_native.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <algorithm>
#include <cmath>
#include <cstring>

using namespace godot;

void EvacPolicyNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "parsed"), &EvacPolicyNative::setup);
	ClassDB::bind_method(D_METHOD("is_ready"), &EvacPolicyNative::is_ready);
	ClassDB::bind_method(D_METHOD("get_obs_size"), &EvacPolicyNative::get_obs_size);
	ClassDB::bind_method(D_METHOD("get_action_size"), &EvacPolicyNative::get_action_size);
	ClassDB::bind_method(D_METHOD("get_hidden_size"), &EvacPolicyNative::get_hidden_size);
	ClassDB::bind_method(D_METHOD("get_state_size"), &EvacPolicyNative::get_state_size);
	ClassDB::bind_method(D_METHOD("has_plasticity"), &EvacPolicyNative::has_plasticity);
	ClassDB::bind_method(D_METHOD("has_attention"), &EvacPolicyNative::has_attention);
	ClassDB::bind_method(D_METHOD("get_last_attention"), &EvacPolicyNative::get_last_attention);
	ClassDB::bind_method(D_METHOD("step", "obs", "state"), &EvacPolicyNative::step);
	ClassDB::bind_method(D_METHOD("step_batch", "obs_flat", "states_flat", "count"), &EvacPolicyNative::step_batch);
}

EvacPolicyNative::Act EvacPolicyNative::parse_act(const String &name) {
	if (name == "relu") {
		return ACT_RELU;
	}
	if (name == "tanh") {
		return ACT_TANH;
	}
	return ACT_NONE;
}

bool EvacPolicyNative::parse_vector(const Variant &v, std::vector<float> &out) {
	if (v.get_type() == Variant::PACKED_FLOAT32_ARRAY) {
		PackedFloat32Array a = v;
		out.resize(a.size());
		if (a.size() > 0) {
			std::memcpy(out.data(), a.ptr(), a.size() * sizeof(float));
		}
		return true;
	}
	if (v.get_type() == Variant::ARRAY) {
		Array a = v;
		out.resize(a.size());
		for (int i = 0; i < a.size(); i++) {
			out[i] = (float)(double)a[i];
		}
		return true;
	}
	return false;
}

bool EvacPolicyNative::parse_matrix(const Variant &v, std::vector<float> &out, int &rows, int &cols) {
	if (v.get_type() != Variant::ARRAY) {
		return false;
	}
	Array outer = v;
	rows = outer.size();
	cols = rows > 0 ? ((Array)outer[0]).size() : 0;
	out.resize((size_t)rows * cols);
	for (int r = 0; r < rows; r++) {
		Array row = outer[r];
		if (row.size() != cols) {
			return false;
		}
		float *dst = out.data() + (size_t)r * cols;
		for (int c = 0; c < cols; c++) {
			dst[c] = (float)(double)row[c];
		}
	}
	return true;
}

bool EvacPolicyNative::parse_linear(const Dictionary &d, Linear &out) {
	if (!d.has("weight") || !d.has("bias")) {
		return false;
	}
	if (!parse_matrix(d["weight"], out.w, out.out_dim, out.in_dim)) {
		return false;
	}
	if (!parse_vector(d["bias"], out.b) || (int)out.b.size() != out.out_dim) {
		return false;
	}
	out.act = d.has("activation") ? parse_act((String)d["activation"]) : ACT_NONE;
	return out.out_dim > 0 && out.in_dim > 0;
}

bool EvacPolicyNative::parse_conv(const Dictionary &d, Conv1D &out) {
	if (!d.has("weight") || !d.has("bias")) {
		return false;
	}
	Array outer = d["weight"];
	out.out_ch = outer.size();
	if (out.out_ch <= 0) {
		return false;
	}
	Array first_in = outer[0];
	out.in_ch = first_in.size();
	if (out.in_ch <= 0) {
		return false;
	}
	Array first_k = first_in[0];
	out.kernel = first_k.size();
	if (out.kernel <= 0) {
		return false;
	}
	out.w.resize((size_t)out.out_ch * out.in_ch * out.kernel);
	size_t idx = 0;
	for (int o = 0; o < out.out_ch; o++) {
		Array in_arr = outer[o];
		for (int ic = 0; ic < out.in_ch; ic++) {
			Array k_arr = in_arr[ic];
			for (int k = 0; k < out.kernel; k++) {
				out.w[idx++] = (float)(double)k_arr[k];
			}
		}
	}
	if (!parse_vector(d["bias"], out.b) || (int)out.b.size() != out.out_ch) {
		return false;
	}
	out.act = d.has("activation") ? parse_act((String)d["activation"]) : ACT_NONE;
	return true;
}

bool EvacPolicyNative::setup(const Dictionary &parsed) {
	ready = false;
	attn_enabled = false;
	plastic_enabled = false;
	if (!parsed.has("format") || (String)parsed["format"] != "evac_recurrent_v1") {
		return false;
	}
	obs_size = (int)parsed.get("obs_size", 0);
	action_size = (int)parsed.get("action_size", 0);
	rays = (int)parsed.get("rays", 24);
	ray_channels = (int)parsed.get("ray_channels", 5);
	entities = (int)parsed.get("entities", 12);
	entity_features = (int)parsed.get("entity_features", 11);
	proprio = (int)parsed.get("proprio", 18);
	hidden_size = (int)parsed.get("hidden_size", 96);
	if (obs_size <= 0 || action_size <= 0 || rays <= 0 || hidden_size <= 0) {
		return false;
	}
	if (rays * ray_channels + entities * entity_features + proprio != obs_size) {
		return false;
	}

	Dictionary norm = parsed["obs_norm"];
	std::vector<float> norm_std;
	if (!parse_vector(norm["mean"], norm_mean) || !parse_vector(norm["std"], norm_std)) {
		return false;
	}
	if ((int)norm_mean.size() != obs_size || (int)norm_std.size() != obs_size) {
		return false;
	}
	norm_clip = (float)(double)norm.get("clip", 10.0);
	norm_inv_std.resize(obs_size);
	for (int i = 0; i < obs_size; i++) {
		norm_inv_std[i] = norm_std[i] > 1e-8f ? 1.0f / norm_std[i] : 1.0f;
	}

	Dictionary geo = parsed["geometry"];
	Array raw_convs = geo["conv"];
	geo_convs.clear();
	int max_conv = rays * ray_channels;
	for (int i = 0; i < raw_convs.size(); i++) {
		Conv1D c;
		if (!parse_conv((Dictionary)raw_convs[i], c)) {
			return false;
		}
		max_conv = std::max(max_conv, c.out_ch * rays);
		geo_convs.push_back(std::move(c));
	}
	if (!parse_linear((Dictionary)geo["linear"], geo_linear)) {
		return false;
	}
	geo_dim = geo_linear.out_dim;

	Dictionary ent = parsed["entity"];
	Array raw_phi = ent["phi"];
	ent_phi.clear();
	int max_phi = entity_features;
	for (int i = 0; i < raw_phi.size(); i++) {
		Linear l;
		if (!parse_linear((Dictionary)raw_phi[i], l)) {
			return false;
		}
		max_phi = std::max(max_phi, std::max(l.in_dim, l.out_dim));
		ent_phi.push_back(std::move(l));
	}
	phi_dim = ent_phi.empty() ? entity_features : ent_phi.back().out_dim;
	if (!parse_linear((Dictionary)ent["rho"], ent_rho)) {
		return false;
	}
	ent_dim = ent_rho.out_dim;

	if (ent.has("attention")) {
		Dictionary attn = ent["attention"];
		attn_heads = (int)attn.get("heads", 0);
		if (attn_heads <= 0 || (phi_dim % attn_heads) != 0) {
			return false;
		}
		attn_head_dim = phi_dim / attn_heads;
		attn_scale = 1.0f / std::sqrt((float)attn_head_dim);
		int qr = 0, qc = 0;
		if (!parse_matrix(attn["query"], attn_q, qr, qc) || qr != attn_heads || qc != attn_head_dim) {
			return false;
		}
		if (!parse_linear((Dictionary)attn["key"], attn_k) || attn_k.in_dim != phi_dim || attn_k.out_dim != phi_dim) {
			return false;
		}
		if (!parse_linear((Dictionary)attn["value"], attn_v) || attn_v.in_dim != phi_dim || attn_v.out_dim != phi_dim) {
			return false;
		}
		attn_enabled = true;
	}
	last_attn.assign(entities, 0.0f);

	Dictionary core = parsed["core"];
	core_in_size = (int)core.get("input_size", geo_dim + ent_dim + proprio);
	hidden_size = (int)core.get("hidden_size", hidden_size);
	if (core_in_size != geo_dim + ent_dim + proprio) {
		return false;
	}
	int r1 = 0, c1 = 0, r2 = 0, c2 = 0;
	if (!parse_matrix(core["weight_ih"], gru_w_ih, r1, c1) || r1 != 3 * hidden_size || c1 != core_in_size) {
		return false;
	}
	if (!parse_matrix(core["weight_hh"], gru_w_hh, r2, c2) || r2 != 3 * hidden_size || c2 != hidden_size) {
		return false;
	}
	if (!parse_vector(core["bias_ih"], gru_b_ih) || (int)gru_b_ih.size() != 3 * hidden_size) {
		return false;
	}
	if (!parse_vector(core["bias_hh"], gru_b_hh) || (int)gru_b_hh.size() != 3 * hidden_size) {
		return false;
	}

	if (parsed.has("plastic")) {
		Dictionary pl = parsed["plastic"];
		plastic_dim = (int)pl.get("dim", 32);
		if (plastic_dim <= 0) {
			return false;
		}
		plastic_h_size = plastic_dim * plastic_dim;
		plastic_h_max = (float)(double)pl.get("h_max", 1.0);
		plastic_mod_scale = (float)(double)pl.get("mod_scale", 0.25);
		plastic_adr_index = (int)pl.get("adrenaline_index", (int)parsed.get("adrenaline_index", obs_size - 1));
		float eta_raw = (float)(double)pl.get("eta_raw", 1.5);
		plastic_eta = 1.0f / (1.0f + std::exp(-eta_raw));
		if (!parse_linear((Dictionary)pl["in_proj"], plastic_in_proj) || plastic_in_proj.in_dim != hidden_size || plastic_in_proj.out_dim != plastic_dim) {
			return false;
		}
		int br = 0, bc = 0, ar = 0, ac = 0;
		if (!parse_matrix(pl["base_weight"], plastic_base_w, br, bc) || br != plastic_dim || bc != plastic_dim) {
			return false;
		}
		if (!parse_vector(pl["base_bias"], plastic_base_b) || (int)plastic_base_b.size() != plastic_dim) {
			return false;
		}
		if (!parse_matrix(pl["alpha"], plastic_alpha, ar, ac) || ar != plastic_dim || ac != plastic_dim) {
			return false;
		}
		Dictionary mod = pl["mod"];
		int mr = 0, mc = 0;
		std::vector<float> mod_b;
		if (!parse_matrix(mod["weight"], plastic_mod_w, mr, mc) || mr != 1 || mc != hidden_size + 1) {
			return false;
		}
		if (!parse_vector(mod["bias"], mod_b) || mod_b.size() != 1) {
			return false;
		}
		plastic_mod_b = mod_b[0];
		if (!parse_linear((Dictionary)pl["out_proj"], plastic_out_proj) || plastic_out_proj.in_dim != plastic_dim || plastic_out_proj.out_dim != hidden_size) {
			return false;
		}
		plastic_enabled = true;
	}

	Array raw_actor = parsed["actor"];
	actor.clear();
	int max_act = hidden_size;
	for (int i = 0; i < raw_actor.size(); i++) {
		Linear l;
		if (!parse_linear((Dictionary)raw_actor[i], l)) {
			return false;
		}
		max_act = std::max(max_act, std::max(l.in_dim, l.out_dim));
		actor.push_back(std::move(l));
	}
	if (actor.empty() || actor.back().out_dim != action_size) {
		return false;
	}

	norm_buf.resize(obs_size);
	conv_a.resize(max_conv);
	conv_b.resize(max_conv);
	phi_a.resize(max_phi);
	phi_b.resize(max_phi);
	ent_h.resize((size_t)entities * phi_dim);
	ent_k.resize((size_t)entities * phi_dim);
	ent_v.resize((size_t)entities * phi_dim);
	attn_scores.resize((size_t)entities * std::max(1, attn_heads));
	attn_weights.resize((size_t)entities * std::max(1, attn_heads));
	ent_mask.resize(entities);
	pool_buf.resize(phi_dim * 2);
	core_in.resize(core_in_size);
	gru_gi.resize(3 * hidden_size);
	gru_gh.resize(3 * hidden_size);
	if (plastic_enabled) {
		pl_x.resize(plastic_dim);
		pl_y.resize(plastic_dim);
		pl_h_out.resize(hidden_size);
	}
	act_a.resize(max_act);
	act_b.resize(max_act);

	ready = true;
	return true;
}

inline float EvacPolicyNative::apply_act(float v, Act act) {
	if (act == ACT_RELU) {
		return v > 0.0f ? v : 0.0f;
	}
	if (act == ACT_TANH) {
		return std::tanh(v);
	}
	return v;
}

void EvacPolicyNative::run_linear(const Linear &l, const float *in, float *out) {
	const int out_dim = l.out_dim;
	const int in_dim = l.in_dim;
	const float *w = l.w.data();
	const float *b = l.b.data();
	const Act act = l.act;
	for (int o = 0; o < out_dim; o++) {
		const float *row = w + (size_t)o * in_dim;
		float sum = b[o];
		for (int i = 0; i < in_dim; i++) {
			sum += row[i] * in[i];
		}
		out[o] = apply_act(sum, act);
	}
}

void EvacPolicyNative::run_conv_circular(const Conv1D &c, int length, const float *in, float *out) {
	const int out_ch = c.out_ch;
	const int in_ch = c.in_ch;
	const int kernel = c.kernel;
	const int pad = kernel >> 1;
	const float *w = c.w.data();
	const float *b = c.b.data();
	const Act act = c.act;
	for (int o = 0; o < out_ch; o++) {
		const float bias_o = b[o];
		float *dst = out + (size_t)o * length;
		const float *wo = w + (size_t)o * in_ch * kernel;
		for (int k = 0; k < length; k++) {
			float sum = bias_o;
			for (int ic = 0; ic < in_ch; ic++) {
				const float *src = in + (size_t)ic * length;
				const float *wk = wo + (size_t)ic * kernel;
				for (int tap = 0; tap < kernel; tap++) {
					int idx = k + tap - pad;
					if (idx < 0) {
						idx += length;
					} else if (idx >= length) {
						idx -= length;
					}
					sum += wk[tap] * src[idx];
				}
			}
			dst[k] = apply_act(sum, act);
		}
	}
}

void EvacPolicyNative::run_one(const double *obs, const float *state, int state_len, float *out) {
	for (int i = 0; i < obs_size; i++) {
		float v = ((float)obs[i] - norm_mean[i]) * norm_inv_std[i];
		if (v < -norm_clip) {
			v = -norm_clip;
		} else if (v > norm_clip) {
			v = norm_clip;
		}
		norm_buf[i] = v;
	}

	for (int ch = 0; ch < ray_channels; ch++) {
		float *dst = conv_a.data() + (size_t)ch * rays;
		for (int k = 0; k < rays; k++) {
			dst[k] = norm_buf[k * ray_channels + ch];
		}
	}
	float *c_in = conv_a.data();
	float *c_out = conv_b.data();
	for (const Conv1D &c : geo_convs) {
		run_conv_circular(c, rays, c_in, c_out);
		std::swap(c_in, c_out);
	}
	run_linear(geo_linear, c_in, core_in.data());

	const int ent_offset = rays * ray_channels;
	float *first_pool = pool_buf.data();
	float *max_pool = pool_buf.data() + phi_dim;
	std::fill(first_pool, first_pool + phi_dim, 0.0f);
	std::fill(max_pool, max_pool + phi_dim, -1e9f);
	std::fill(last_attn.begin(), last_attn.end(), 0.0f);
	int valid_count = 0;
	for (int e = 0; e < entities; e++) {
		const int base = ent_offset + e * entity_features;
		const bool valid = obs[base] > 0.5;
		ent_mask[e] = valid ? 1 : 0;
		if (!valid) {
			continue;
		}
		valid_count++;
		const float *in_p = norm_buf.data() + base;
		float *out_p = phi_a.data();
		float *spare_p = phi_b.data();
		for (const Linear &l : ent_phi) {
			run_linear(l, in_p, out_p);
			in_p = out_p;
			std::swap(out_p, spare_p);
		}
		float *he = ent_h.data() + (size_t)e * phi_dim;
		std::memcpy(he, in_p, (size_t)phi_dim * sizeof(float));
		for (int i = 0; i < phi_dim; i++) {
			float v = in_p[i];
			if (!attn_enabled) {
				first_pool[i] += v;
			}
			if (v > max_pool[i]) {
				max_pool[i] = v;
			}
		}
		if (attn_enabled) {
			run_linear(attn_k, he, ent_k.data() + (size_t)e * phi_dim);
			run_linear(attn_v, he, ent_v.data() + (size_t)e * phi_dim);
		}
	}
	if (valid_count > 0) {
		if (attn_enabled) {
			for (int h_idx = 0; h_idx < attn_heads; h_idx++) {
				const float *q = attn_q.data() + (size_t)h_idx * attn_head_dim;
				float max_s = -1e30f;
				for (int e = 0; e < entities; e++) {
					if (!ent_mask[e]) {
						attn_scores[(size_t)e * attn_heads + h_idx] = -1e9f;
						continue;
					}
					const float *ke = ent_k.data() + (size_t)e * phi_dim + (size_t)h_idx * attn_head_dim;
					float dot = 0.0f;
					for (int d = 0; d < attn_head_dim; d++) {
						dot += ke[d] * q[d];
					}
					float s = dot * attn_scale;
					attn_scores[(size_t)e * attn_heads + h_idx] = s;
					if (s > max_s) {
						max_s = s;
					}
				}
				double sum_exp = 0.0;
				for (int e = 0; e < entities; e++) {
					if (!ent_mask[e]) {
						attn_weights[(size_t)e * attn_heads + h_idx] = 0.0f;
						continue;
					}
					double ex = std::exp((double)attn_scores[(size_t)e * attn_heads + h_idx] - (double)max_s);
					attn_weights[(size_t)e * attn_heads + h_idx] = (float)ex;
					sum_exp += ex;
				}
				float inv_sum = sum_exp > 0.0 ? (float)(1.0 / sum_exp) : 0.0f;
				for (int e = 0; e < entities; e++) {
					if (!ent_mask[e]) {
						continue;
					}
					float w = attn_weights[(size_t)e * attn_heads + h_idx] * inv_sum;
					attn_weights[(size_t)e * attn_heads + h_idx] = w;
					last_attn[e] += w / (float)attn_heads;
					const float *ve = ent_v.data() + (size_t)e * phi_dim + (size_t)h_idx * attn_head_dim;
					float *dst = first_pool + (size_t)h_idx * attn_head_dim;
					for (int d = 0; d < attn_head_dim; d++) {
						dst[d] += w * ve[d];
					}
				}
			}
		} else {
			float inv = 1.0f / (float)valid_count;
			for (int i = 0; i < phi_dim; i++) {
				first_pool[i] *= inv;
			}
			for (int e = 0; e < entities; e++) {
				if (ent_mask[e]) {
					last_attn[e] = inv;
				}
			}
		}
	} else {
		std::fill(max_pool, max_pool + phi_dim, 0.0f);
	}
	run_linear(ent_rho, pool_buf.data(), core_in.data() + geo_dim);

	const int proprio_offset = ent_offset + entities * entity_features;
	std::memcpy(core_in.data() + geo_dim + ent_dim, norm_buf.data() + proprio_offset, (size_t)proprio * sizeof(float));

	std::vector<float> zero_h;
	const float *h = state;
	if (h == nullptr || state_len < hidden_size) {
		zero_h.assign(hidden_size, 0.0f);
		h = zero_h.data();
	}
	const int gates = 3 * hidden_size;
	float *gi = gru_gi.data();
	float *gh = gru_gh.data();
	for (int g = 0; g < gates; g++) {
		double si = gru_b_ih[g];
		const float *wi = gru_w_ih.data() + (size_t)g * core_in_size;
		for (int i = 0; i < core_in_size; i++) {
			si += (double)wi[i] * (double)core_in[i];
		}
		gi[g] = (float)si;
		double sh = gru_b_hh[g];
		const float *wh = gru_w_hh.data() + (size_t)g * hidden_size;
		for (int i = 0; i < hidden_size; i++) {
			sh += (double)wh[i] * (double)h[i];
		}
		gh[g] = (float)sh;
	}
	float *h_next = out + action_size;
	int h2 = hidden_size * 2;
	for (int i = 0; i < hidden_size; i++) {
		double rg = 1.0 / (1.0 + std::exp(-((double)gi[i] + (double)gh[i])));
		double zg = 1.0 / (1.0 + std::exp(-((double)gi[hidden_size + i] + (double)gh[hidden_size + i])));
		double ng = std::tanh((double)gi[h2 + i] + rg * (double)gh[h2 + i]);
		h_next[i] = (float)((1.0 - zg) * ng + zg * (double)h[i]);
	}

	const float *actor_in = h_next;
	if (plastic_enabled) {
		run_linear(plastic_in_proj, h_next, pl_x.data());
		const bool has_hebb = (state != nullptr && state_len >= hidden_size + plastic_h_size);
		const float *hebb_in = has_hebb ? (state + hidden_size) : nullptr;
		for (int i = 0; i < plastic_dim; i++) {
			double sum = plastic_base_b[i];
			const size_t row_off = (size_t)i * plastic_dim;
			for (int j = 0; j < plastic_dim; j++) {
				const size_t idx = row_off + j;
				double w_eff = (double)plastic_base_w[idx];
				if (has_hebb) {
					w_eff += (double)plastic_alpha[idx] * (double)hebb_in[idx];
				}
				sum += w_eff * (double)pl_x[j];
			}
			pl_y[i] = (float)std::tanh(sum);
		}
		double adr = (plastic_adr_index >= 0 && plastic_adr_index < obs_size) ? obs[plastic_adr_index] : 0.0;
		if (adr < 0.0) {
			adr = 0.0;
		} else if (adr > 1.0) {
			adr = 1.0;
		}
		double mod_lin = plastic_mod_b;
		for (int i = 0; i < hidden_size; i++) {
			mod_lin += (double)plastic_mod_w[i] * (double)h_next[i];
		}
		mod_lin += (double)plastic_mod_w[hidden_size] * adr;
		double m = (double)plastic_mod_scale * std::tanh(mod_lin);
		float *hebb_out = h_next + hidden_size;
		for (int i = 0; i < plastic_dim; i++) {
			const size_t row_off = (size_t)i * plastic_dim;
			const double yi = (double)pl_y[i];
			for (int j = 0; j < plastic_dim; j++) {
				const size_t idx = row_off + j;
				double prev_h = has_hebb ? (double)hebb_in[idx] : 0.0;
				double next_h = (double)plastic_eta * prev_h + m * yi * (double)pl_x[j];
				if (next_h < -(double)plastic_h_max) {
					next_h = -(double)plastic_h_max;
				} else if (next_h > (double)plastic_h_max) {
					next_h = (double)plastic_h_max;
				}
				hebb_out[idx] = (float)next_h;
			}
		}
		run_linear(plastic_out_proj, pl_y.data(), pl_h_out.data());
		for (int i = 0; i < hidden_size; i++) {
			pl_h_out[i] += h_next[i];
		}
		actor_in = pl_h_out.data();
	}

	const float *a_in = actor_in;
	float *a_out = act_a.data();
	float *a_spare = act_b.data();
	for (const Linear &l : actor) {
		run_linear(l, a_in, a_out);
		a_in = a_out;
		std::swap(a_out, a_spare);
	}
	for (int i = 0; i < action_size; i++) {
		out[i] = std::clamp(a_in[i], -1.0f, 1.0f);
	}
}

PackedFloat32Array EvacPolicyNative::get_last_attention() const {
	PackedFloat32Array arr;
	arr.resize((int)last_attn.size());
	if (!last_attn.empty()) {
		std::memcpy(arr.ptrw(), last_attn.data(), last_attn.size() * sizeof(float));
	}
	return arr;
}

PackedFloat32Array EvacPolicyNative::step(const PackedFloat64Array &obs, const PackedFloat32Array &state) {
	PackedFloat32Array out;
	if (!ready || obs.size() < obs_size) {
		return out;
	}
	const int st_size = get_state_size();
	out.resize(action_size + st_size);
	run_one(obs.ptr(), state.ptr(), (int)state.size(), out.ptrw());
	return out;
}

PackedFloat32Array EvacPolicyNative::step_batch(const PackedFloat64Array &obs_flat, const PackedFloat32Array &states_flat, int count) {
	PackedFloat32Array out;
	if (!ready || count <= 0 || obs_flat.size() < (int64_t)count * obs_size) {
		return out;
	}
	const int st_size = get_state_size();
	bool has_states = states_flat.size() >= (int64_t)count * st_size;
	int stride = action_size + st_size;
	out.resize((int64_t)count * stride);
	const double *o = obs_flat.ptr();
	const float *s = has_states ? states_flat.ptr() : nullptr;
	float *dst = out.ptrw();
	for (int n = 0; n < count; n++) {
		run_one(o + (size_t)n * obs_size, has_states ? s + (size_t)n * st_size : nullptr, has_states ? st_size : 0, dst + (size_t)n * stride);
	}
	return out;
}
