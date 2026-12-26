#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <vector>

namespace godot {

class EvacPolicyNative : public RefCounted {
	GDCLASS(EvacPolicyNative, RefCounted)

	enum Act : int {
		ACT_NONE = 0,
		ACT_RELU = 1,
		ACT_TANH = 2,
	};

	struct Linear {
		int in_dim = 0;
		int out_dim = 0;
		Act act = ACT_NONE;
		std::vector<float> w;
		std::vector<float> b;
	};

	struct Conv1D {
		int in_ch = 0;
		int out_ch = 0;
		int kernel = 0;
		Act act = ACT_NONE;
		std::vector<float> w;
		std::vector<float> b;
	};

	bool ready = false;
	int obs_size = 0;
	int action_size = 0;
	int rays = 0;
	int ray_channels = 0;
	int entities = 0;
	int entity_features = 0;
	int proprio = 0;
	int hidden_size = 0;
	int core_in_size = 0;
	int phi_dim = 0;
	int geo_dim = 0;
	int ent_dim = 0;
	float norm_clip = 10.0f;

	std::vector<float> norm_mean;
	std::vector<float> norm_inv_std;
	std::vector<Conv1D> geo_convs;
	Linear geo_linear;
	std::vector<Linear> ent_phi;
	Linear ent_rho;

	bool attn_enabled = false;
	int attn_heads = 0;
	int attn_head_dim = 0;
	float attn_scale = 1.0f;
	std::vector<float> attn_q;
	Linear attn_k;
	Linear attn_v;
	std::vector<float> last_attn;

	std::vector<float> gru_w_ih;
	std::vector<float> gru_w_hh;
	std::vector<float> gru_b_ih;
	std::vector<float> gru_b_hh;

	bool plastic_enabled = false;
	int plastic_dim = 0;
	int plastic_h_size = 0;
	float plastic_h_max = 1.0f;
	float plastic_mod_scale = 0.25f;
	int plastic_adr_index = 269;
	float plastic_eta = 0.8175745f;
	Linear plastic_in_proj;
	std::vector<float> plastic_base_w;
	std::vector<float> plastic_base_b;
	std::vector<float> plastic_alpha;
	std::vector<float> plastic_mod_w;
	float plastic_mod_b = 0.0f;
	Linear plastic_out_proj;

	std::vector<Linear> actor;

	std::vector<float> norm_buf;
	std::vector<float> conv_a;
	std::vector<float> conv_b;
	std::vector<float> phi_a;
	std::vector<float> phi_b;
	std::vector<float> ent_h;
	std::vector<float> ent_k;
	std::vector<float> ent_v;
	std::vector<float> attn_scores;
	std::vector<float> attn_weights;
	std::vector<uint8_t> ent_mask;
	std::vector<float> pool_buf;
	std::vector<float> core_in;
	std::vector<float> gru_gi;
	std::vector<float> gru_gh;
	std::vector<float> pl_x;
	std::vector<float> pl_y;
	std::vector<float> pl_h_out;
	std::vector<float> act_a;
	std::vector<float> act_b;

	static Act parse_act(const String &name);
	static bool parse_linear(const Dictionary &d, Linear &out);
	static bool parse_conv(const Dictionary &d, Conv1D &out);
	static bool parse_matrix(const Variant &v, std::vector<float> &out, int &rows, int &cols);
	static bool parse_vector(const Variant &v, std::vector<float> &out);
	static inline float apply_act(float v, Act act);
	static void run_linear(const Linear &l, const float *in, float *out);
	static void run_conv_circular(const Conv1D &c, int length, const float *in, float *out);
	void run_one(const double *obs, const float *state, int state_len, float *out);

protected:
	static void _bind_methods();

public:
	bool setup(const Dictionary &parsed);
	bool is_ready() const { return ready; }
	int get_obs_size() const { return obs_size; }
	int get_action_size() const { return action_size; }
	int get_hidden_size() const { return hidden_size; }
	int get_state_size() const { return hidden_size + (plastic_enabled ? plastic_h_size : 0); }
	bool has_plasticity() const { return plastic_enabled; }
	bool has_attention() const { return attn_enabled; }
	PackedFloat32Array get_last_attention() const;
	PackedFloat32Array step(const PackedFloat64Array &obs, const PackedFloat32Array &state);
	PackedFloat32Array step_batch(const PackedFloat64Array &obs_flat, const PackedFloat32Array &states_flat, int count);
};

}
